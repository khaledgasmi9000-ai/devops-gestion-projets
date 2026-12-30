#!/usr/bin/env bash
# Local git server for tests, until the project is on your GitHub. Publishes the current state of the project folder.
# In WSL:  sudo bash /mnt/d/Personal/devops/projet/setup/local_git_repo.sh
set -euo pipefail
PROJET=$(cd "$(dirname "$0")/.." && pwd); BARE=/srv/git/projet.git; W=/srv/git/work
export GIT_AUTHOR_NAME=local-test GIT_AUTHOR_EMAIL=local-test@localhost GIT_COMMITTER_NAME=local-test GIT_COMMITTER_EMAIL=local-test@localhost
git config --system --get-all safe.directory | grep -q '^/srv/git' || git config --system --add safe.directory '/srv/git/*'
[ -d $BARE ] || { mkdir -p /srv/git; git init -q --bare -b main $BARE; git init -q -b main $W; git -C $W remote add origin $BARE; }
find $W -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
tar -C "$PROJET" --exclude=node_modules --exclude=dist --exclude=target --exclude=.git --exclude=.angular -cf - . | tar -C $W --no-same-owner --no-overwrite-dir -xf -
git -C $W add -A; git -C $W diff --cached --quiet || git -C $W commit -q -m "Test version $(date '+%F %T')"
git -C $W push -q origin main
systemctl is-active -q git-local || systemd-run -q --unit=git-local git daemon --reuseaddr --listen=127.0.0.1 --base-path=/srv/git --export-all /srv/git
sleep 1; git ls-remote git://localhost/projet.git
