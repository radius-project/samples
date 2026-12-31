extension radius

param environment string

@secure()
param postgresPassword string

@description('vote image, built from src/vote.')
param voteImage string = 'ghcr.io/radius-project/samples/voting-app-vote@sha256:9c07f412dbbf6965abd42b455f72fbe03e328b60ecf3a1e6d18a3045de065041'

@description('worker image, built from src/worker.')
param workerImage string = 'ghcr.io/radius-project/samples/voting-app-worker@sha256:dd295e8d7a12ae55dec6b2eecf396b51c484e375c21db4357e4c03ceb9afc9fe'

@description('result image, built from src/result.')
param resultImage string = 'ghcr.io/radius-project/samples/voting-app-result@sha256:935cae80b60360bbc7c6b9e56c844f8825155954160e3bbd90c6b5fb2c56bd3a'

@description('Hostname the Gateway routes to the vote UI.')
param voteHostname string = 'vote.localhost'

@description('Hostname the Gateway routes to the result UI.')
param resultHostname string = 'result.localhost'

var postgresUsername = 'myadmin'

resource votingApp 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'example-voting-app'
  properties: {
    environment: environment
  }
}

// The recipe for each Environment writes the cache's connection URL, including
// any access key, to a managed secret. vote and worker read it as REDIS_URL.
var redisUrl = {
  valueFrom: {
    secretKeyRef: {
      secretName: redis.properties.secrets.name
      key: 'url'
    }
  }
}

resource voteContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'vote'
  properties: {
    environment: environment
    application: votingApp.id
    containers: {
      vote: {
        image: voteImage
        ports: {
          web: {
            containerPort: 80
          }
        }
        env: {
          REDIS_URL: redisUrl
        }
      }
      worker: {
        image: workerImage
        env: {
          POSTGRES_DB: {
            value: 'votes'
          }
          POSTGRES_HOST: {
            value: postgresDb.properties.host
          }
          POSTGRES_PASSWORD: {
            value: postgresPassword
          }
          POSTGRES_PORT: {
            value: '5432'
          }
          POSTGRES_SSLMODE: {
            value: 'prefer'
          }
          POSTGRES_USER: {
            value: postgresUsername
          }
          REDIS_URL: redisUrl
        }
      }
    }
    connections: {
      redis: {
        source: redis.id
        disableDefaultEnvVars: true
      }
      postgresdb: {
        source: postgresDb.id
        disableDefaultEnvVars: true
      }
    }
  }
}

resource resultContainer 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'result'
  properties: {
    environment: environment
    application: votingApp.id
    containers: {
      result: {
        image: resultImage
        ports: {
          web: {
            containerPort: 80
          }
        }
        env: {
          PORT: {
            value: '80'
          }
          POSTGRES_DB: {
            value: 'votes'
          }
          POSTGRES_HOST: {
            value: postgresDb.properties.host
          }
          POSTGRES_PASSWORD: {
            value: postgresPassword
          }
          POSTGRES_PORT: {
            value: '5432'
          }
          POSTGRES_SSLMODE: {
            value: 'prefer'
          }
          POSTGRES_USER: {
            value: postgresUsername
          }
        }
      }
    }
    connections: {
      postgresdb: {
        source: postgresDb.id
        disableDefaultEnvVars: true
      }
    }
  }
}

// Both UIs use root-absolute paths, so the Gateway splits them by hostname.
resource voteRoute 'Radius.Compute/routes@2025-08-01-preview' = {
  name: 'vote-route'
  properties: {
    environment: environment
    application: votingApp.id
    kind: 'HTTP'
    hostnames: [
      voteHostname
    ]
    rules: [
      {
        matches: [
          {
            httpPath: '/'
          }
        ]
        destinationContainer: {
          resourceId: voteContainer.id
          containerName: 'vote'
          containerPort: 80
        }
      }
    ]
  }
}

resource resultRoute 'Radius.Compute/routes@2025-08-01-preview' = {
  name: 'result-route'
  properties: {
    environment: environment
    application: votingApp.id
    kind: 'HTTP'
    hostnames: [
      resultHostname
    ]
    rules: [
      {
        matches: [
          {
            httpPath: '/'
          }
        ]
        destinationContainer: {
          resourceId: resultContainer.id
          containerName: 'result'
          containerPort: 80
        }
      }
    ]
  }
}

resource redis 'Radius.Data/redisCaches@2025-08-01-preview' = {
  name: 'redis'
  properties: {
    environment: environment
    application: votingApp.id
    size: 'S'
  }
}

resource postgresDb 'Radius.Data/postgreSqlDatabases@2025-08-01-preview' = {
  name: 'db'
  properties: {
    environment: environment
    application: votingApp.id
    username: postgresUsername
    password: postgresPassword
    database: 'votes'
    size: 'S'
  }
}
