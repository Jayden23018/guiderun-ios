#!/usr/bin/env bash
# 目录锁（mkdir 是原子的）。由 scripts/device-test.sh 和 scripts/preview-build.sh source，
# 两边共用同一个判定，自测在 scripts/validate-device-lock.sh（第 13–14 条）。
#
# dir_lock_try <锁目录>
#   0 = 拿到了，pid 已写进 <锁目录>/pid（调用方自己 trap 释放）
#   1 = 被占着：持有者进程活着，或对方刚 mkdir、还没来得及写 pid（DIR_LOCK_OWNER 为空）
#   2 = 锁目录所在的目录不可写，永远拿不到
#   DIR_LOCK_OWNER      返回 1 时是持有者 pid（可能为空）
#   DIR_LOCK_RECLAIMED  这次回收过死锁时为被回收的持有者 pid（空 pid 超时回收则为「未知」），否则为空
#
# 🔴 空 pid 不能当死锁立刻回收（#794）：mkdir 成功到写入 pid 之间有一个窗口。
# 在这个窗口里读到的 pid 是空的，立刻 rm -rf 会把别人**刚拿到**的锁删掉，两个进程同时认为自己持锁，
# 并发跑同一台真机，互相把 runner 装掉。空 pid 只有在锁目录超过 DIR_LOCK_STALE_EMPTY_SECONDS 秒没变才回收
# （持有者在 mkdir 和写 pid 之间被 kill -9 才会留下这种锁）。
DIR_LOCK_STALE_EMPTY_SECONDS="${DIR_LOCK_STALE_EMPTY_SECONDS:-30}"

# 目录的修改时间（秒）。GNU stat 与 BSD stat 的参数不同，先试 GNU 的（BSD 上 -c 会报错）。
dir_lock_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || date +%s
}

dir_lock_try() {
  local dir="$1" age
  DIR_LOCK_OWNER=""
  DIR_LOCK_RECLAIMED=""
  while ! mkdir "$dir" 2>/dev/null; do
    [ -w "$(dirname "$dir")" ] || return 2
    [ -d "$dir" ] || continue                    # 刚被释放：马上再抢
    DIR_LOCK_OWNER="$(cat "$dir/pid" 2>/dev/null || true)"
    if [ -n "$DIR_LOCK_OWNER" ]; then
      kill -0 "$DIR_LOCK_OWNER" 2>/dev/null && return 1
      DIR_LOCK_RECLAIMED="$DIR_LOCK_OWNER"       # 持有者已不在：回收死锁
      rm -rf "$dir"
      continue
    fi
    age=$(( $(date +%s) - $(dir_lock_mtime "$dir") ))
    [ "$age" -gt "$DIR_LOCK_STALE_EMPTY_SECONDS" ] || return 1
    DIR_LOCK_RECLAIMED="未知"
    rm -rf "$dir"
  done
  printf '%s\n' "$$" >"$dir/pid"
  return 0
}
