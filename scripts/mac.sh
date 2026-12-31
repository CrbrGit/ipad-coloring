#!/usr/bin/env bash
# Syncs the project to the build Mac and runs a command there, from the project folder.
#   scripts/mac.sh 'swift test --package-path Packages/ColoringCore'
# Set COLORING_MAC (user@host) and optionally COLORING_KEY (SSH key), here or in the untracked .mac.env.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f .mac.env ]; then . ./.mac.env; fi
: "${COLORING_MAC:?Set COLORING_MAC to user@host}"
key=${COLORING_KEY:-$HOME/.ssh/id_ed25519}
ssh_opts="-i $key -o IdentitiesOnly=yes -o BatchMode=yes"
rsync -az --delete -e "ssh $ssh_opts" \
  --exclude .git --exclude .claude --exclude .mac.env --exclude .build --exclude build \
  --exclude .work --exclude '*.xcodeproj' ./ "$COLORING_MAC:ipad-coloring/"
[ $# -eq 0 ] && exit 0
# shellcheck disable=SC2086,SC2029
ssh $ssh_opts "$COLORING_MAC" "cd ipad-coloring && $*"
