#!/bin/bash
# gnustep-base 1.31.1 raises "the volatile domain ... already exists" from
# -setVolatileDomain:forName: when the domain is there, and NSArgumentDomain
# always is; newer base replaces it. A test that sets it without removing it
# first dies silently on 1.31.1 (the B2 gate). Each call must follow a
# -removeVolatileDomainForName: for the same domain within the 3 lines before.
status=0
for f in Tests/View/*.m Tests/Engine/*.m Tools/*.m Source/*/*.m; do
  [ -f "$f" ] || continue
  awk -v F="$f" '
    { line[NR] = $0 }
    /setVolatileDomain:.*forName: *NSArgumentDomain/ {
      ok = 0
      for (i = NR; i >= NR - 3 && i > 0; i--) if (line[i] ~ /removeVolatileDomainForName: *NSArgumentDomain/) ok = 1
      if (!ok) { print F ":" NR ": setVolatileDomain on NSArgumentDomain without removing it first (raises on gnustep-base 1.31.1)"; bad = 1 }
    }
    END { exit bad }' "$f" || status=1
done
[ $status = 0 ] && echo "VOLATILEDOMAIN OK" || echo "VOLATILEDOMAIN FAIL"
exit $status
