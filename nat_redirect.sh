#!/system/bin/sh
# Redirect the official CQ2 addresses to the PC, from inside the (rooted) LDPlayer, no memory patching.
# Needs: adb reverse tcp:9547 tcp:9547 ; adb reverse tcp:16008 tcp:5816 (already working for the user)
# Run:   adb push nat_redirect.sh /data/local/tmp/ && adb shell su -c "sh /data/local/tmp/nat_redirect.sh"
# Undo:  adb shell su -c "sh /data/local/tmp/nat_redirect.sh undo"
MODE=$1
for f in /proc/sys/net/ipv4/conf/*/route_localnet; do echo 1 > $f; done
# update/file servers (autoupdate.ini host list, port 9547) -> local 9547
for ip in 8.208.98.42 47.253.102.27 184.175.115.38; do
  iptables -t nat -D OUTPUT -p tcp -d $ip --dport 9547 -j DNAT --to-destination 127.0.0.1:9547 2>/dev/null
  [ "$MODE" = undo ] || iptables -t nat -A OUTPUT -p tcp -d $ip --dport 9547 -j DNAT --to-destination 127.0.0.1:9547
done
# world servers (all 24 worlds share this address) -> local 16008 (adb reverse maps it to PC 5816)
iptables -t nat -D OUTPUT -p tcp -d 170.33.9.35 --dport 16008 -j DNAT --to-destination 127.0.0.1:16008 2>/dev/null
[ "$MODE" = undo ] || iptables -t nat -A OUTPUT -p tcp -d 170.33.9.35 --dport 16008 -j DNAT --to-destination 127.0.0.1:16008
iptables -t nat -L OUTPUT -n -v
