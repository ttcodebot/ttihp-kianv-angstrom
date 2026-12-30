#!/bin/zsh
# gl/run.sh netlist name "SEED MODE OUT IN T" ...
cd /tmp/ka/plus; export PATH=/home/ttuser/tools/oss-cad-suite/bin:$PATH; P=/home/ttuser/.ciel/ihp-sg13cmos5l/libs.ref; SR=($P/sg13cmos5l_sram/verilog/RM_IHPSG13_1P_{1024x16_c2_bm_bist,256x16_c2_bm_bist,256x8_c3_bm_bist,core_behavioral_bm_bist}.v)
python3 gl/mkinit.py $1 gl/init_$2.v || exit 1
iverilog -g2012 -DFUNCTIONAL -s tb -s init -o gl/$2.vvp $1 $P/sg13cmos5l_stdcell/verilog/sg13cmos5l_{udp,stdcell}.v $SR gl/tb.v gl/init_$2.v 2>&1 | grep -iE "error" | head -4
n=$2; shift 2; for a in "$@"; do set -- ${=a}; echo "$1 $2 $3 $4 $5"; done | xargs -P 4 -L 1 sh -c 'r=$(timeout 3000 vvp gl/'$n'.vvp +SEED=$0 +MODE=$1 +OUT=$2 +IN=$3 +T=$4 +LIMIT=200000 | grep -E "DONE|TIMEOUT|HALT|result|^X" | head -3 | tr "\n" ";"); echo "seed $0 mode $1 out $2 in $3 T $4: $r"'
