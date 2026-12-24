#!/usr/bin/env bash
# Beban uji performa Postgres, MariaDB, Redis dan Mongo PARALEL, murni baca (generate_series / seq + tabel TEMP sesi).
# Kredensial hanya dari lingkungan, tidak pernah ditulis/dicetak:
#   PGPASSWORD=... MYSQL_PWD=... ./tests/db-load.sh        (PGUSER default postgres, MYSQL_USER default root)
# Database yang variabelnya tidak diisi dilewati. Tidak ada data pengguna yang diubah.
PGUSER=${PGUSER:-postgres}; MYSQL_USER=${MYSQL_USER:-root}; HOST=${DB_HOST:-127.0.0.1}
t() { local s=$(date +%s.%N); "$@" >/dev/null 2>"${ERR:-/dev/null}"; local rc=$?; printf '%.2f' "$(echo "$(date +%s.%N) - $s" | bc)"; return $rc; }
pg() { PGCONNECT_TIMEOUT=5 psql -h "$HOST" -U "$PGUSER" -d postgres -X -q -t -A -v ON_ERROR_STOP=1 -c "$1"; }
my() { mariadb -h "$HOST" -u "$MYSQL_USER" --connect-timeout=5 -N -B -e "$1" 2>&1; }
run_pg() {
  [ -n "$PGPASSWORD" ] || { echo "[postgres] dilewati (PGPASSWORD kosong)"; return; }
  ERR=/tmp/pg-err.txt
  v=$(pg 'SELECT split_part(version(),$$ $$,2)' 2>/tmp/pg-err.txt) || { echo "[postgres] GAGAL konek: $(head -1 /tmp/pg-err.txt | cut -c1-90)"; return 1; }
  echo "[postgres $v] mulai"
  echo "[postgres] CPU  sum(sqrt) 20 juta baris : $(t pg 'SELECT sum(sqrt(i)) FROM generate_series(1,20000000) i') s"
  echo "[postgres] sort md5 2 juta baris         : $(t pg 'SELECT count(*) FROM (SELECT md5(i::text) h FROM generate_series(1,2000000) i ORDER BY h) s') s"
  echo "[postgres] tulis+indeks TEMP 1 juta baris: $(t pg 'CREATE TEMP TABLE t AS SELECT i, md5(i::text) h FROM generate_series(1,1000000) i; CREATE INDEX ON t(h); SELECT count(*) FROM t WHERE h LIKE $$ab%$$') s"
  echo "[postgres] selesai"
}
run_my() {
  [ -n "$MYSQL_PWD" ] || { echo "[mariadb] dilewati (MYSQL_PWD kosong)"; return; }
  v=$(my 'SELECT VERSION()') ; case "$v" in ERROR*|"") echo "[mariadb] GAGAL konek: $(echo "$v" | head -1 | cut -c1-90)"; return 1;; esac
  echo "[mariadb $v] mulai"
  q() { ERR=/dev/null; local s=$(date +%s.%N); my "$1" >/dev/null; printf '%.2f' "$(echo "$(date +%s.%N) - $s" | bc)"; }
  echo "[mariadb] CPU  sum(sqrt) 20 juta baris : $(q 'SELECT SUM(SQRT(seq)) FROM seq_1_to_20000000') s"
  echo "[mariadb] sort md5 2 juta baris         : $(q 'SELECT COUNT(*) FROM (SELECT MD5(seq) h FROM seq_1_to_2000000 ORDER BY h LIMIT 2000000) s') s"
  echo "[mariadb] tulis+indeks TEMP 1 juta baris: $(q 'CREATE TEMPORARY TABLE t (i INT, h CHAR(32)) ENGINE=InnoDB; INSERT INTO t SELECT seq, MD5(seq) FROM seq_1_to_1000000; CREATE INDEX ix ON t(h); SELECT COUNT(*) FROM t WHERE h LIKE "ab%"') s"
  echo "[mariadb] selesai"
}
run_redis() {
  [ "$(redis-cli -h "$HOST" ping 2>&1)" = PONG ] || { echo "[redis] dilewati/GAGAL: $(redis-cli -h "$HOST" ping 2>&1 | head -1 | cut -c1-60)"; return 1; }
  n=$(redis-cli -h "$HOST" -n 15 DBSIZE | awk '{print $NF}')
  [ "$n" = 0 ] || { echo "[redis] DILEWATI: db 15 tidak kosong ($n kunci); tidak mau menyentuh data"; return 1; }
  echo "[redis $(redis-server --version | grep -o 'v=[0-9.]*')] mulai (hanya db 15, dikosongkan lagi di akhir)"
  out=$(redis-benchmark -h "$HOST" --dbnum 15 -q -n 300000 -c 25 -t set,get,incr,lpush,lpop 2>&1 | tr '\r' '\n' | grep 'requests per second' | sed 's/ requests per second.*//' | tr '\n' ' ')
  echo "[redis] permintaan/detik -> $out"
  redis-cli -h "$HOST" -n 15 FLUSHDB >/dev/null; echo "[redis] selesai (db 15 kosong: $(redis-cli -h "$HOST" -n 15 DBSIZE))"
}
run_mongo() {
  C=${MONGO_CONTAINER:-mongo_tape_dev}; docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | grep -q true || { echo "[mongo] dilewati (container $C mati)"; return 1; }
  m() { docker exec -i "$C" mongosh --quiet "$@" 2>&1; }
  ex=$(m --eval 'db.getMongo().getDBNames().includes("hl_bench")')
  [ "$ex" = false ] || { echo "[mongo] DILEWATI: db hl_bench sudah ada atau tidak terjangkau ($ex)"; return 1; }
  echo "[mongo $(m --eval 'db.version()')] mulai (menulis hanya ke db hl_bench, di-drop di akhir)"
  q() { local s=$(date +%s.%N); m --eval "$1" >/dev/null; printf '%.2f' "$(echo "$(date +%s.%N) - $s" | bc)"; }
  echo "[mongo] CPU  agregasi sum(sqrt) 2 juta   : $(q 'db.getSiblingDB("hl_bench").aggregate([{$documents:[{},{},{},{},{},{},{},{}]},{$project:{r:{$range:[0,250000]}}},{$unwind:"$r"},{$group:{_id:null,s:{$sum:{$sqrt:"$r"}}}}]).toArray()') s"
  echo "[mongo] tulis 200 ribu dok + indeks + cari: $(q 'const d=db.getSiblingDB("hl_bench"); for(let b=0;b<20;b++){const a=[];for(let i=0;i<10000;i++){const n=b*10000+i;a.push({i:n,h:n.toString(16)+"-"+(n*2654435761%4294967296).toString(36)})} d.t.insertMany(a,{ordered:false})} d.t.createIndex({h:1}); d.t.countDocuments({h:{$regex:"^ab"}})') s"
  m --eval 'db.getSiblingDB("hl_bench").dropDatabase().ok' >/dev/null; echo "[mongo] selesai (hl_bench dihapus: $(m --eval 'db.getMongo().getDBNames().includes("hl_bench")'))"
}
command -v bc >/dev/null || { echo "butuh bc"; exit 2; }
start=$(date +%s)
run_pg & P1=$!
run_my & P2=$!
run_redis & P3=$!
run_mongo & P4=$!
wait $P1; r1=$?; wait $P2; r2=$?; wait $P3; r3=$?; wait $P4; r4=$?
echo "total paralel: $(( $(date +%s)-start )) detik"
exit $(( r1 | r2 | r3 | r4 ))
