#!/bin/sh
set -eu

LABEL=${1:?usage: benchmarks/rollout.sh <label>}
RUNS=${RUNS:-5}
RATE=${RATE:-150}
CTX=${CTX:-k3d-lms-bench}
NS=${NS:-lms}
TAG=${TAG:-bench}
OUT=benchmarks/results/rollout-$LABEL.txt
SUMMARY=$(mktemp)
K="kubectl --context $CTX -n $NS"

now() { perl -MTime::HiRes=time -e 'printf "%.1f\n", time'; }

helm --kube-context "$CTX" -n "$NS" upgrade --install lms deploy/helm/lms \
	--set image.tag="$TAG" --set frontend.replicas=1 --wait >/dev/null

mkdir -p benchmarks/results
{
	echo "# $LABEL, commit $(git rev-parse --short HEAD), $(date '+%Y-%m-%d %H:%M')"
	echo "# GET /v1/courses at $RATE req/s for 90 s, rollout restart of 5 api replicas at 20 s"
	printf '%-4s %10s %7s %8s\n' run rollout_s failed p95_ms
} | tee "$OUT"

for i in $(seq "$RUNS"); do
	$K rollout status deploy/api >/dev/null
	while $K get pods -l app=api --no-headers | grep -q Terminating; do sleep 1; done
	sleep 10

	k6 run --quiet -e RATE="$RATE" -e SUMMARY="$SUMMARY" benchmarks/k6/rollout.js >/dev/null 2>&1 &
	sleep 20
	start=$(now)
	$K rollout restart deploy/api >/dev/null
	$K rollout status deploy/api --timeout=10m >/dev/null
	end=$(now)
	wait

	python3 - "$SUMMARY" "$i" "$start" "$end" <<'PY' | tee -a "$OUT"
import json, sys
m = json.load(open(sys.argv[1]))
failed = m["http_req_failed"]["values"]["passes"]
p95 = m["http_req_duration"]["values"]["p(95)"]
print(f"{sys.argv[2]:<4} {float(sys.argv[4]) - float(sys.argv[3]):>10.1f} {failed:>7} {p95:>8.1f}")
PY
done

awk '!/^#/ && $1 != "run" { r[NR]=$2; f[NR]=$3; p[NR]=$4; n++ }
	function med(a,  i,j,t,v,k) { k=0; for (i in a) v[++k]=a[i]
		for (i=1;i<=k;i++) for (j=i+1;j<=k;j++) if (v[j]<v[i]) { t=v[i]; v[i]=v[j]; v[j]=t }
		return v[int((k+1)/2)] }
	END { printf "%-4s %10.1f %7d %8.1f\n", "med", med(r), med(f), med(p) }' "$OUT" | tee -a "$OUT"
rm -f "$SUMMARY"
