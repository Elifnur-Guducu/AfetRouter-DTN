#!/bin/bash
cd ~/the-one

run() {
  local n=$1 base=$2; shift 2
  sed "s/^Scenario.name = .*/Scenario.name = $n/" $base > ${n}_settings.txt
  for line in "$@"; do
    key="${line%% =*}"
    if grep -q "^$key = " ${n}_settings.txt; then
      sed -i "s|^$key = .*|$line|" ${n}_settings.txt
    else
      echo "$line" >> ${n}_settings.txt
    fi
  done
  ./one.sh -b 1 ${n}_settings.txt > /dev/null 2>&1 || echo "HATA: $n"
}

stats() {
  for s in 1 2 3 4 5; do
    n=${2}_s$s
    sos=$(awk '$1 !~ /^#/ && NF && $2 ~ /^SOS[0-9]/' reports/${n}_DeliveredMessagesReport.txt | wc -l)
    gen=$(awk '$1 !~ /^#/ && NF && $2 ~ /^GEN[0-9]/' reports/${n}_DeliveredMessagesReport.txt | wc -l)
    p=$(grep -h delivery_prob reports/${n}_MessageStatsReport.txt | awk '{print $2}')
    o=$(grep -h overhead_ratio reports/${n}_MessageStatsReport.txt | awk '{print $2}')
    echo "$sos $gen $p $o"
  done | awk -v L="$1" '{a+=$1; g+=$2; b+=$3; c+=$4; a2+=$1*$1; b2+=$3*$3; n++}
    END {printf "%-20s SOS=%.0f+-%.0f  GEN=%.0f  teslim=%%%.1f+-%.1f  overhead=%.1f\n", L, a/n, sqrt(a2/n-(a/n)^2), g/n, 100*b/n, 100*sqrt(b2/n-(b/n)^2), c/n}'
}

for s in 1 2 3 4 5; do
  run v4_c1266_s$s v2_afet_settings.txt "MovementModel.rngSeed = $s" "AfetRouter.copiesSos = 12" "AfetRouter.copiesOk = 6" "AfetRouter.copiesGen = 6"
  run v4_c1263_s$s v2_afet_settings.txt "MovementModel.rngSeed = $s" "AfetRouter.copiesSos = 12" "AfetRouter.copiesOk = 6" "AfetRouter.copiesGen = 3"
done

echo "== E) sinifa gore kopya hakki (SOS/OK/GEN), 5 tohum =="
stats "Spray and Wait 6" v3_snw
stats "AfetRouter 6/6/6" v3_afet
stats "AfetRouter 12/6/6" v4_c1266
stats "AfetRouter 12/6/3" v4_c1263
