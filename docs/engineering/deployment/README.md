# Deployment Documentation

Deployment strategy, infrastructure setup, CI/CD pipeline, monitoring, and backup strategy.

**Key Documents:**
- `DEPLOYMENT.md` - Deployment phases, infrastructure, scaling strategy
- `backup.sh`, `restore_chat_files.sh` - Nightly backup and the file step of a restore (DEPLOYMENT.md section 8); `backup_rehearsal.sh` tests both on a development computer
- [GitHub Actions test workflows](GITHUB_ACTIONS.md) - Linux/Android test routing, screenshot artifacts, fixtures, and failure diagnosis
