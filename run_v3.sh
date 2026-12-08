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
  printf "%-14s" $1; cls $1
  grep -h "delivery_prob\|overhead_ratio" reports/$1_MessageStatsReport.txt | tr '\n' ' '
  echo
}

stats() {
  for s in 1 2 3 4 5; do
    n=${2}_s$s
    sos=$(awk '$1 !~ /^#/ && NF && $2 ~ /^SOS[0-9]/' reports/${n}_DeliveredMessagesReport.txt | wc -l)
    p=$(grep -h delivery_prob reports/${n}_MessageStatsReport.txt | awk '{print $2}')
    d=0
    if [ -n "$3" ]; then
      d=$(awk '/^\[/ {x=0; next} NF==2 && $2<=0 {x++} END {print x+0}' reports/${n}_EnergyLevelReport.txt)
    fi
    echo "$sos $p $d"
  done | awk -v L="$1" '{a+=$1; b+=$2; c+=$3; a2+=$1*$1; b2+=$2*$2; c2+=$3*$3; n++}
    END {printf "%-16s SOS=%.0f+-%.0f  teslim=%%%.1f+-%.1f  olu=%.0f+-%.0f\n", L, a/n, sqrt(a2/n-(a/n)^2), 100*b/n, 100*sqrt(b2/n-(b/n)^2), c/n, sqrt(c2/n-(c/n)^2)}'
}

echo "== A) ust sinir: Epidemic, sinirsiz tampon ve TTL =="
run v3_ub v2_epi_settings.txt "Group.bufferSize = 1G" "Group.msgTtl = 1000"
for n in v2_snw v2_afet v3_ub; do res $n; done

echo "== B) mesaj boyutu (SOS ve OK boyutu degisiyor) =="
for sz in 50k,100k 500k,1M; do
  tag=${sz%%,*}
  run v3_snw_m$tag v2_snw_settings.txt "Events1.size = $sz" "Events2.size = $sz"
  run v3_afet_m$tag v2_afet_settings.txt "Events1.size = $sz" "Events2.size = $sz"
done
for n in v2_snw v2_afet v3_snw_m50k v3_afet_m50k v3_snw_m500k v3_afet_m500k; do res $n; done

echo "== C) kopya sayisi (AfetRouter, 6 = onceki sonuc) =="
for c in 3 12; do
  run v3_afet_c$c v2_afet_settings.txt "SprayAndWaitRouter.nrofCopies = $c"
done
for n in v3_afet_c3 v2_afet v3_afet_c12; do res $n; done

echo "== D) 5 rastgelelik tohumu, ortalama +- std =="
for s in 1 2 3 4 5; do
  run v3_epi_s$s v2_epi_settings.txt "MovementModel.rngSeed = $s"
  run v3_snw_s$s v2_snw_settings.txt "MovementModel.rngSeed = $s"
  run v3_afet_s$s v2_afet_settings.txt "MovementModel.rngSeed = $s"
  run v3_f5_s$s v2_b250_f5_settings.txt "MovementModel.rngSeed = $s"
  run v3_pc_s$s v2_b250_pc_settings.txt "MovementModel.rngSeed = $s"
done
stats "Epidemic" v3_epi
stats "Spray and Wait" v3_snw
stats "AfetRouter" v3_afet
stats "pil250 sabit5" v3_f5 250
stats "pil250 pacing" v3_pc 250
