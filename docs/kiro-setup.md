# Kiro CLI Setup

## First-time Authentication

If you haven't authenticated with Kiro CLI yet, you'll need to do so before using the sandbox:

```bash
# On your host machine (outside the container)
kiro-cli auth login
```

This creates:
- `~/.local/share/kiro-cli/data.sqlite3` - Auth tokens and session data
- `~/.kiro/` - Settings, MCP config, custom agents

## What Gets Mounted

The sandbox mounts these directories read-only from your host:
- `~/.local/share/kiro-cli` → credentials database
- `~/.kiro` → configuration and settings

On container startup, these are copied into writable volumes so Kiro CLI can function normally.

## Security Notes

### Credential Cleanup
When the container exits, all Kiro auth tokens are automatically deleted from the session database using:
```sql
DELETE FROM auth_kv WHERE key LIKE 'kirocli:%:token';
```

This targets authentication tokens (e.g., `kirocli:social:token`, `kirocli:oidc:token`) while preserving other session data like command history, conversations, and state which are stored in separate tables.

### Network Access
Kiro CLI requires access to these AWS endpoints:
- `q.us-east-1.amazonaws.com` - Amazon Q service
- `codewhisperer.us-east-1.amazonaws.com` - CodeWhisperer API
- `oidc.us-east-1.amazonaws.com` - Authentication
- `kiro.dev`, `app.kiro.dev`, `cli.kiro.dev` - Kiro services

**Security Note**: These AWS endpoints are broadly scoped. If you install other AWS SDKs or tools in the container, they could potentially use these same endpoints. The firewall only restricts by domain, not by which process makes the request.

## Troubleshooting

### "Not authenticated" errors
If you see authentication errors inside the container:
1. Exit the container
2. Run `kiro-cli auth login` on your host
3. Restart the container

### Missing configuration
If your MCP servers or custom agents aren't available:
1. Check that `~/.kiro/` exists on your host
2. Verify it contains your configuration files
3. Restart the container to re-copy the settings
