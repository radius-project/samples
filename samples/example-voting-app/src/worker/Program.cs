using System;
using System.Data.Common;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading;
using Newtonsoft.Json;
using Npgsql;
using StackExchange.Redis;

namespace Worker
{
    public class Program
    {
        public static int Main(string[] args)
        {
            try
            {
                var pgsql = OpenDbConnection(DbConnectionString());
                var redisConn = OpenRedisConnection();
                var redis = redisConn.GetDatabase();

                // Keep alive is not implemented in Npgsql yet. This workaround was recommended:
                // https://github.com/npgsql/npgsql/issues/1214#issuecomment-235828359
                var keepAliveCommand = pgsql.CreateCommand();
                keepAliveCommand.CommandText = "SELECT 1";

                var definition = new { vote = "", voter_id = "" };
                while (true)
                {
                    // Slow down to prevent CPU spike, only query each 100ms
                    Thread.Sleep(100);

                    // Reconnect redis if down
                    if (redisConn == null || !redisConn.IsConnected) {
                        Console.WriteLine("Reconnecting Redis");
                        redisConn = OpenRedisConnection();
                        redis = redisConn.GetDatabase();
                    }
                    string json = redis.ListLeftPopAsync("votes").Result;
                    if (json != null)
                    {
                        var vote = JsonConvert.DeserializeAnonymousType(json, definition);
                        Console.WriteLine($"Processing vote for '{vote.vote}' by '{vote.voter_id}'");
                        // Reconnect DB if down
                        if (!pgsql.State.Equals(System.Data.ConnectionState.Open))
                        {
                            Console.WriteLine("Reconnecting DB");
                            pgsql = OpenDbConnection(DbConnectionString());
                        }
                        else
                        { // Normal +1 vote requested
                            UpdateVote(pgsql, vote.voter_id, vote.vote);
                        }
                    }
                    else
                    {
                        keepAliveCommand.ExecuteNonQuery();
                    }
                }
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine(ex.ToString());
                return 1;
            }
        }

        private static NpgsqlConnection OpenDbConnection(string connectionString)
        {
            NpgsqlConnection connection;

            while (true)
            {
                try
                {
                    connection = new NpgsqlConnection(connectionString);
                    connection.Open();
                    break;
                }
                catch (SocketException)
                {
                    Console.Error.WriteLine("Waiting for db");
                    Thread.Sleep(1000);
                }
                catch (DbException)
                {
                    Console.Error.WriteLine("Waiting for db");
                    Thread.Sleep(1000);
                }
            }

            Console.Error.WriteLine("Connected to db");

            var command = connection.CreateCommand();
            command.CommandText = @"CREATE TABLE IF NOT EXISTS votes (
                                        id VARCHAR(255) NOT NULL UNIQUE,
                                        vote VARCHAR(255) NOT NULL
                                    )";
            command.ExecuteNonQuery();

            return connection;
        }

        private static string Env(string name, string fallback)
        {
            var value = Environment.GetEnvironmentVariable(name);
            return string.IsNullOrEmpty(value) ? fallback : value;
        }

        private static string DbConnectionString()
            => new NpgsqlConnectionStringBuilder
            {
                Host = Env("POSTGRES_HOST", "db"),
                Port = int.Parse(Env("POSTGRES_PORT", "5432")),
                Username = Env("POSTGRES_USER", "postgres"),
                Password = Env("POSTGRES_PASSWORD", "postgres"),
                Database = Env("POSTGRES_DB", "postgres"),
                SslMode = Enum.Parse<SslMode>(Env("POSTGRES_SSLMODE", "Disable"), true),
                // Like libpq sslmode=prefer/require: encrypt without verifying the server certificate.
                TrustServerCertificate = true
            }.ConnectionString;

        private static string RedisConfiguration()
        {
            // REDIS_URL is redis://[:password@]host:port or rediss:// for TLS. Split it by
            // hand because cloud access keys can contain characters, such as '/', that
            // are not valid unescaped in a URL.
            var url = Env("REDIS_URL", "");
            if (url == "")
            {
                // Use IP address to workaround https://github.com/StackExchange/StackExchange.Redis/issues/410
                var ipAddress = GetIp(Env("REDIS_HOST", "redis"));
                Console.WriteLine($"Found redis at {ipAddress}");
                return $"{ipAddress}:{Env("REDIS_PORT", "6379")}";
            }

            var schemeEnd = url.IndexOf("://", StringComparison.Ordinal);
            var scheme = schemeEnd < 0 ? "" : url.Substring(0, schemeEnd);
            if (scheme != "redis" && scheme != "rediss")
            {
                throw new ArgumentException("REDIS_URL must start with redis:// or rediss://");
            }

            var rest = url.Substring(schemeEnd + 3);
            var at = rest.LastIndexOf('@');
            var userInfo = at < 0 ? "" : rest.Substring(0, at);
            var address = (at < 0 ? rest : rest.Substring(at + 1)).Split('/')[0];
            var colon = userInfo.IndexOf(':');
            var password = colon < 0 ? userInfo : userInfo.Substring(colon + 1);

            var options = ConfigurationOptions.Parse(address);
            options.Ssl = scheme == "rediss";
            if (password != "")
            {
                options.Password = password;
            }
            Console.WriteLine($"Found redis at {address}");
            return options.ToString(includePassword: true);
        }

        private static ConnectionMultiplexer OpenRedisConnection()
        {
            var configuration = RedisConfiguration();

            while (true)
            {
                try
                {
                    Console.Error.WriteLine("Connecting to redis");
                    return ConnectionMultiplexer.Connect(configuration);
                }
                catch (RedisConnectionException)
                {
                    Console.Error.WriteLine("Waiting for redis");
                    Thread.Sleep(1000);
                }
            }
        }

        private static string GetIp(string hostname)
            => Dns.GetHostEntryAsync(hostname)
                .Result
                .AddressList
                .First(a => a.AddressFamily == AddressFamily.InterNetwork)
                .ToString();

        private static void UpdateVote(NpgsqlConnection connection, string voterId, string vote)
        {
            var command = connection.CreateCommand();
            try
            {
                command.CommandText = "INSERT INTO votes (id, vote) VALUES (@id, @vote)";
                command.Parameters.AddWithValue("@id", voterId);
                command.Parameters.AddWithValue("@vote", vote);
                command.ExecuteNonQuery();
            }
            catch (DbException)
            {
                command.CommandText = "UPDATE votes SET vote = @vote WHERE id = @id";
                command.ExecuteNonQuery();
            }
            finally
            {
                command.Dispose();
            }
        }
    }
}