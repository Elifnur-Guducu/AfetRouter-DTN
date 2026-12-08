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

cls() {
  for c in SOS OK GEN; do
    printf "%s=%s " $c $(awk -v c=$c '$1 !~ /^#/ && NF && $2 ~ ("^" c "[0-9]")' reports/$1_DeliveredMessagesReport.txt | wc -l)
  done
}

res() {
  printf "%-13s" $1; cls $1
  grep -h "delivery_prob\|overhead_ratio" reports/$1_MessageStatsReport.txt | tr '\n' ' '
  if [ -n "$2" ]; then
    awk -v I=$2 '/^\[/ {s=0; d=0; next} NF==2 && $2!="NaN" {s+=I-$2; if ($2<=0) d++} END {printf "olu=%d", d}' reports/$1_EnergyLevelReport.txt
  fi
  echo
}

cp afet2_base.txt v2e_base.txt
sed -i 's/^Report.nrofReports = .*/Report.nrofReports = 4/' v2e_base.txt
cat >> v2e_base.txt << 'EOT'

Report.report4 = EnergyLevelReport
Report.granularity = 3600
Group.initialEnergy = 100000
Group.scanEnergy = 0.1
Group.scanResponseEnergy = 0.1
Group.transmitEnergy = 0.2
Group.energyWarmup = 0
EOT

echo "== B) oncelik parcalari (v2) =="
run v2_a1 v2_afet_settings.txt "AfetRouter.sendPriority = true" "AfetRouter.dropPriority = false"
run v2_a2 v2_afet_settings.txt "AfetRouter.sendPriority = false" "AfetRouter.dropPriority = true"
for n in v2_snw v2_a1 v2_a2 v2_afet; do res $n; done

echo "== C) tampon boyutu (v2) =="
for b in 1M 2M; do
  run v2_snw_b$b v2_snw_settings.txt "Group.bufferSize = $b"
  run v2_afet_b$b v2_afet_settings.txt "Group.bufferSize = $b"
done
for n in v2_snw_b1M v2_afet_b1M v2_snw_b2M v2_afet_b2M v2_snw v2_afet; do res $n; done

echo "== D) sinirli pil (v2) =="
for B in 150 250 400; do
  echo "-- pil $B --"
  R="Group.router = AfetRouter"; E="Group.initialEnergy = $B"
  run v2_b${B}_f2 v2e_base.txt "$R" "$E" "Group.net.scanInterval = 2"
  run v2_b${B}_f5 v2e_base.txt "$R" "$E" "Group.net.scanInterval = 5"
  run v2_b${B}_f10 v2e_base.txt "$R" "$E" "Group.net.scanInterval = 10"
  run v2_b${B}_ad v2e_base.txt "$R" "$E" "Group.net.scanInterval = 2" "AfetRouter.adaptiveScan = true" "AfetRouter.scanIntervalMid = 5" "AfetRouter.scanIntervalLow = 10" "AfetRouter.battMid = 0.5" "AfetRouter.battLow = 0.2"
  run v2_b${B}_pc v2e_base.txt "$R" "$E" "Group.net.scanInterval = 2" "AfetRouter.pacing = true" "AfetRouter.targetLifetime = 43200" "AfetRouter.checkEvery = 600"
  for k in f2 f5 f10 ad pc; do res v2_b${B}_$k $B; done
done
