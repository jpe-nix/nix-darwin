# Caddy lines that answer request counts without a token: this method and exact path only.
port: ''
  @status {
    method GET
    path /api/status
  }
  handle @status {
    rewrite * /api/status
    reverse_proxy 127.0.0.1:${toString port}
  }
''
