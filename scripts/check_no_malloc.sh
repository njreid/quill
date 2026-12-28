#!/usr/bin/env bash
# Adversarial static verification: ensures object files in the Reducer / Arena FFI
# boundary contain ZERO undefined references to heap allocator symbols.
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "usage: $0 <object.o> [object2.o ...]" >&2
    exit 2
fi

BANNED_REGEX='^[[:space:]]*U[[:space:]]+(__libc_)?(malloc|calloc|realloc|reallocarray|free|aligned_alloc|posix_memalign|valloc|memalign|strdup|strndup)(@.*)?$'

failed=0
for obj in "$@"; do
    if [[ ! -f "$obj" ]]; then
        echo "ERROR: object file not found: $obj" >&2
        exit 2
    fi
    hits="$(nm -u "$obj" | grep -E "$BANNED_REGEX" || true)"
    if [[ -n "$hits" ]]; then
        echo "FAIL [Arena Principle Violation]: banned heap allocator symbols in $obj:" >&2
        echo "$hits" >&2
        failed=1
    else
        echo "PASS [Zero-Malloc]: $obj"
    fi
done

exit "$failed"
