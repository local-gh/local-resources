if [ -n "$ENV_FILE" ]; then
    echo "Skipping nginx env setup"
else
    ENV_FILE=".env"
    source ./load_env.sh
fi

IFS=' ' read -ra STACK_ARRAY <<< "$STACKS"

export host="\$host" server_port="\$server_port" http_x_csrf_token="\$http_x_csrf_token" http_authorization="\$http_authorization" http_cookie="\$http_cookie" remote_addr="\$remote_addr" proxy_add_x_forwarded_for="\$proxy_add_x_forwarded_for" scheme="\$scheme" http_upgrade="\$http_upgrade" connection_upgrade="\$connection_upgrade" request_uri="\$request_uri" redirect_to_https="\$redirect_to_https" is_localhost="\$is_localhost" http_x_forwarded_proto="\$http_x_forwarded_proto" forwarded_proto="\$forwarded_proto"

append_nginx_block_if_replicas() {
    local replicas="${1:-0}"
    local template="$2"
    local output="$3"

    if [[ "${replicas}" -gt 0 ]]; then
        envsubst < "${template}" >> "${output}"
        echo "" >> "${output}"
        echo "Included nginx block from ${template}"
    else
        echo "Skipping nginx block ${template} (replicas=${replicas})"
    fi
}

if [[ "${STACK_ARRAY[@]}" =~ "core" ]]; then
    : > ./volumes/nginx/conf.d/http/core.conf
    # Only browser-facing routes belong on the public ingress. Supabase Studio
    # and Logflare are admin/console UIs; access them with kubectl port-forward.
    append_nginx_block_if_replicas "${CORE_KONG_REPLICAS:-0}" ./volumes/nginx/conf.d/http/core-kong.conf.template ./volumes/nginx/conf.d/http/core.conf

    if [[ -s ./volumes/nginx/conf.d/http/core.conf ]]; then
        export NGINX_CORE_HTTP_CONFIG="include /etc/nginx/conf.d/http/core.conf;"
    else
        export NGINX_CORE_HTTP_CONFIG=""
        echo "No core HTTP nginx hosts enabled"
    fi
else
    echo "Skipping nginx core config"
    export NGINX_CORE_HTTP_CONFIG=""
fi

if [[ "${STACK_ARRAY[@]}" =~ "ecommerce" ]]; then
    # The local stack consumes Medusa over cluster DNS. Its admin/API URL is
    # intentionally not published on the shared ingress.
    : > ./volumes/nginx/conf.d/http/ecommerce.conf
    echo "Medusa ingress disabled; use kubectl port-forward for admin access"
    export NGINX_ECOMMERCE_HTTP_CONFIG=""
else
    echo "Skipping nginx ecommerce config"
    export NGINX_ECOMMERCE_HTTP_CONFIG=""
fi

if [[ "${STACK_ARRAY[@]}" =~ "ai" ]]; then
    export NGINX_AI_HTTP_CONFIG=""
else
    echo "Skipping nginx ai config"
    export NGINX_AI_HTTP_CONFIG=""
fi

if [[ "${STACK_ARRAY[@]}" =~ "blog" ]]; then
    : > ./volumes/nginx/conf.d/http/blog.conf
    append_nginx_block_if_replicas "${BLOG_GHOST_REPLICAS:-0}" ./volumes/nginx/conf.d/http/blog-ghost.conf.template ./volumes/nginx/conf.d/http/blog.conf

    if [[ -s ./volumes/nginx/conf.d/http/blog.conf ]]; then
        export NGINX_BLOG_HTTP_CONFIG="include /etc/nginx/conf.d/http/blog.conf;"
    else
        export NGINX_BLOG_HTTP_CONFIG=""
        echo "No blog HTTP nginx hosts enabled"
    fi
else
    echo "Skipping nginx blog config"
    export NGINX_BLOG_HTTP_CONFIG=""
fi

if [[ "${STACK_ARRAY[@]}" =~ "s3" ]]; then
    if [[ "${S3_MINIO_REPLICAS:-0}" -gt 0 ]]; then
        if [[ -z "${NGINX_MINIO_HOST_URL:-}" ]]; then
            echo "Error: NGINX_MINIO_HOST_URL is required when s3/minio is enabled"
            exit 1
        fi
    fi
    # Publish the S3 endpoint only. The MinIO console is an admin UI and is
    # reached through kubectl port-forward.
    : > ./volumes/nginx/conf.d/http/s3.conf
    append_nginx_block_if_replicas "${S3_MINIO_REPLICAS:-0}" ./volumes/nginx/conf.d/http/s3-minio.conf.template ./volumes/nginx/conf.d/http/s3.conf

    if [[ -s ./volumes/nginx/conf.d/http/s3.conf ]]; then
        export NGINX_S3_HTTP_CONFIG="include /etc/nginx/conf.d/http/s3.conf;"
    else
        export NGINX_S3_HTTP_CONFIG=""
        echo "No s3 HTTP nginx hosts enabled"
    fi
else
    echo "Skipping nginx s3 config"
    export NGINX_S3_HTTP_CONFIG=""
fi

envsubst < ./volumes/nginx/nginx.conf.template > ./volumes/nginx/nginx.conf
