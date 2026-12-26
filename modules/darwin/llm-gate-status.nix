# Caddy lines that answer request counts to the token holder. They have their own upstream
# connections, so running generations never delay them.
port: ''
  @status {
    method GET
    path /api/status
    header Authorization "Bearer {env.LLM_LARGE_BEARER_TOKEN}"
  }
  handle @status {
    rewrite * /api/status
    reverse_proxy 127.0.0.1:${toString port}
  }
''
