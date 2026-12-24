#!/usr/bin/env bash
# Pemeriksaan kestabilan paralel: RAM, CPU, load, PSI, suhu, baterai, service. Pasif (hanya membaca).
# Pakai: stability-check.sh [detik=120] [label]. Keluar 0 bila semua dimensi lolos.
SECS=${1:-120}; LABEL=${2:-pemeriksaan}; OUT=$(mktemp)
B=/sys/class/power_supply/BAT0; NC=$(nproc)
for h in /sys/class/hwmon/hwmon*; do [ "$(cat $h/name)" = coretemp ] && CT=$h/temp1_input; done
cpu_idle() { awk '/^cpu /{print $5+$6, $2+$3+$4+$5+$6+$7+$8}' /proc/stat; }
read -r i0 t0 < <(cpu_idle)
for i in $(seq 1 $((SECS/2))); do
  sleep 2; read -r i1 t1 < <(cpu_idle); used=$(( 100*( (t1-t0)-(i1-i0) )/(t1-t0) )); i0=$i1; t0=$t1
  echo "$used,$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo),$(awk '/SwapTotal/{t=$2}/SwapFree/{f=$2}END{print int((t-f)/1024)}' /proc/meminfo),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/memory),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/cpu),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/io),$(cut -d' ' -f1 /proc/loadavg),$(( $(cat $CT)/1000 )),$(cat $B/power_now),$(cat $B/capacity),$(cat $B/status | tr -d ,)" >> $OUT
done
svc=""; for u in mariadb postgresql@17-main docker tailscaled earlyoom cool-guard; do systemctl is-active --quiet $u || svc="$svc $u"; done
chrome=$(kill -0 "$(pgrep -xo chrome)" 2>/dev/null && echo ok || echo MATI)
python3 -I - "$OUT" "$LABEL" "$NC" "${svc:-ok}" "$chrome" <<'PY'
import sys,statistics as st
rows=[l.strip().split(',') for l in open(sys.argv[1])]; label,nc,svc,chrome=sys.argv[2],int(sys.argv[3]),sys.argv[4],sys.argv[5]
col=lambda i,f=float:[f(r[i]) for r in rows]
cpu,mem,swap,pm,pc,pio,load,temp,pw,cap=col(0),col(1),col(2),col(3),col(4),col(5),col(6),col(7),[x/1e6 for x in col(8)],col(9)
status=rows[-1][10]; med=st.median(pw); fails=[]
def chk(name,ok,txt): print(f"  {'ok   ' if ok else 'GAGAL'} {name:<26} {txt}"); (None if ok else fails.append(name))
print(f"== {label}: {len(rows)} sampel, status baterai {status}")
chk("RAM tersedia",min(mem)>=800,f"min {min(mem):.0f} MB, rata-rata {st.mean(mem):.0f} MB (batas >= 800)")
chk("swap tidak melonjak",max(swap)-min(swap)<=1500,f"{min(swap):.0f}->{max(swap):.0f} MB (perubahan <= 1500)")
chk("tekanan memori (PSI)",max(pm)<25,f"puncak {max(pm):.1f} (batas < 25)")
chk("tekanan CPU (PSI)",max(pc)<60,f"puncak {max(pc):.1f} (batas < 60)")
chk("tekanan I/O (PSI)",max(pio)<40,f"puncak {max(pio):.1f} (batas < 40)")
chk("load average",max(load)<=nc*1.5,f"puncak {max(load):.2f} dari {nc} thread (batas {nc*1.5:.1f})")
chk("pemakaian CPU",st.mean(cpu)<85,f"rata-rata {st.mean(cpu):.0f}%, puncak {max(cpu):.0f}% (rata-rata < 85)")
chk("suhu CPU",max(temp)<68,f"puncak {max(temp):.0f} C (batas < 68)")
if status=="Discharging":
    chk("daya baterai tanpa lonjakan",max(pw)<=max(2.2*med,med+4),f"median {med:.1f} W, puncak {max(pw):.1f} W (batas 2.2x median)")
    drop=cap[0]-cap[-1]; chk("penurunan baterai",drop<=2,f"{cap[0]:.0f}% -> {cap[-1]:.0f}% selama {len(rows)*2}s")
else: print(f"  info  daya baterai: status {status}, uji lonjakan daya dilewati")
chk("service tetap hidup",svc=="ok",svc if svc!="ok" else "semua aktif")
chk("Chrome utama",chrome=="ok",chrome)
print("HASIL:", "LOLOS" if not fails else "GAGAL -> "+", ".join(fails)); sys.exit(0 if not fails else 1)
PY
rc=$?; rm -f $OUT; exit $rc
