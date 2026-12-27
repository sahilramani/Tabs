# Records where the app spends its time once it has been busy for 12 seconds.
seen=""; hot=0
while sleep 3; do
  pid=$(pgrep -f '/Tabs.app/Tabs' | head -1)
  [ -n "$pid" ] || { hot=0; continue; }
  cpu=$(ps -o %cpu= -p "$pid" | awk '{print int($1)}')
  if [ "${cpu:-0}" -gt 70 ]; then hot=$((hot + 1)); else hot=0; fi
  if [ "$hot" -ge 4 ] && [ "$pid" != "$seen" ]; then
    seen=$pid
    echo "$pid $cpu% $(ps -o args= -p "$pid" | sed 's/.*Tabs.app//')" >> /tmp/sampled.txt
    sudo sample "$pid" 3 -mayDie -file "/tmp/sample-$pid.txt" > /dev/null 2>&1
  fi
done
