#!/bin/bash
set -eo pipefail

# Digest the :latest tag points to right now, asked to Docker Hub itself. The server pulls through mirror.gcr.io, which
# can serve the previous image of a moved tag for a while: a deploy right after the push would run the old version.
hub_digest() {
    local token
    token=$(curl -fsS --retry 3 --max-time 20 "https://auth.docker.io/token?service=registry.docker.io&scope=repository:$1:pull" | jq -er .token) || return 1
    # HEAD: does not count against the pull quota
    curl -fsS --retry 3 --max-time 20 --head -H "Authorization: Bearer $token" \
        -H "Accept: application/vnd.oci.image.index.v1+json" -H "Accept: application/vnd.docker.distribution.manifest.list.v2+json" \
        -H "Accept: application/vnd.oci.image.manifest.v1+json" -H "Accept: application/vnd.docker.distribution.manifest.v2+json" \
        "https://registry-1.docker.io/v2/$1/manifests/$2" | tr -d '\r' | sed -nE 's/^docker-content-digest: (sha256:[0-9a-f]{64})$/\1/Ip' | grep .
}

#Download new image version, by digest: a mirror can't serve another one
image=silarhi/symfony-docker-ci
digest=$(hub_digest "$image" latest) || { echo "ERROR: no digest for $image:latest on Docker Hub, nothing deployed" >&2; exit 1; }
docker pull "$image@$digest"
docker tag "$image@$digest" "$image:latest"

#Set maintenance mode to perform critical operations (database, upgrades, ...)
APP_MAINTENANCE=1 docker compose up -d
#i.e: docker-compose exec -T app bin/console doctrine:migration:migrate -n
sleep 10; #for demo purpose

#back to prod
docker compose up -d
