from flask import Flask, render_template, request, make_response, g
from redis import Redis
import os
import socket
import random
import json
import logging

option_a = os.getenv('OPTION_A', "Cats")
option_b = os.getenv('OPTION_B', "Dogs")
hostname = socket.gethostname()

def redis_settings():
    # REDIS_URL is redis://[:password@]host:port or rediss:// for TLS. Split it by
    # hand because cloud access keys can contain characters, such as '/', that
    # are not valid unescaped in a URL.
    url = os.getenv('REDIS_URL', '')
    if not url:
        return {'host': os.getenv('REDIS_HOST', 'redis'), 'port': int(os.getenv('REDIS_PORT', '6379'))}
    scheme, sep, rest = url.partition('://')
    if not sep or scheme not in ('redis', 'rediss'):
        raise ValueError('REDIS_URL must start with redis:// or rediss://')
    userinfo, _, address = rest.rpartition('@')
    host, _, port = address.split('/', 1)[0].rpartition(':')
    password = userinfo.partition(':')[2] if ':' in userinfo else userinfo
    return {'host': host, 'port': int(port), 'password': password or None, 'ssl': scheme == 'rediss'}

redis_options = redis_settings()

app = Flask(__name__)

gunicorn_error_logger = logging.getLogger('gunicorn.error')
app.logger.handlers.extend(gunicorn_error_logger.handlers)
app.logger.setLevel(logging.INFO)

def get_redis():
    if not hasattr(g, 'redis'):
        g.redis = Redis(db=0, socket_timeout=5, **redis_options)
    return g.redis

@app.route("/", methods=['POST','GET'])
def hello():
    voter_id = request.cookies.get('voter_id')
    if not voter_id:
        voter_id = hex(random.getrandbits(64))[2:-1]

    vote = None

    if request.method == 'POST':
        redis = get_redis()
        vote = request.form['vote']
        app.logger.info('Received vote for %s', vote)
        data = json.dumps({'voter_id': voter_id, 'vote': vote})
        redis.rpush('votes', data)

    resp = make_response(render_template(
        'index.html',
        option_a=option_a,
        option_b=option_b,
        hostname=hostname,
        vote=vote,
    ))
    resp.set_cookie('voter_id', voter_id)
    return resp


if __name__ == "__main__":
    app.run(host='0.0.0.0', port=80, debug=True, threaded=True)
