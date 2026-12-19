#!/usr/bin/env bats
# Running-session guard: Claude Code signs a session out when the global
# login is swapped to another account under it, so blob switches are
# refused while `claude` runs on the global store.

load 'helpers/common'

setup() {
  setup_sandbox
  use_linux
}

@test "use refuses to swap the global login under a running claude" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 4242 "/usr/local/bin/claude --resume"

  run "$CLSW" use alice
  [ "$status" -eq 1 ]
  assert_contains "$output" "running on the global login (pid 4242)"
  assert_contains "$output" "isolate alice"
  # the live store still holds bob
  [ "$(cat "$CREDS_FILE")" = "$(oauth_blob B)" ]
}

@test "use --force and CLAUDE_SWITCH_FORCE override the guard" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 4242 "claude"

  run "$CLSW" use --force alice
  [ "$status" -eq 0 ]
  [ "$(cat "$CREDS_FILE")" = "$(oauth_blob A)" ]

  CLAUDE_SWITCH_FORCE=1 run "$CLSW" use bob
  [ "$status" -eq 0 ]
  [ "$(cat "$CREDS_FILE")" = "$(oauth_blob B)" ]
}

@test "use of the already-active profile is allowed while claude runs" {
  make_profile alice A alice@example.com
  fake_claude_running 4242 "claude"
  run "$CLSW" use alice
  [ "$status" -eq 0 ]
}

@test "isolated sessions do not block a switch (Linux /proc env)" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 4242 "claude" "CLAUDE_CONFIG_DIR=$HOME/.config/claudeswitch/homes/work"

  run "$CLSW" use alice
  [ "$status" -eq 0 ]
  [ "$(cat "$CREDS_FILE")" = "$(oauth_blob A)" ]
}

@test "isolated sessions do not block a switch (macOS ps -E env)" {
  use_macos
  write_keychain "$(oauth_blob A)"
  write_identity alice@example.com
  run "$CLSW" save alice
  [ "$status" -eq 0 ]
  write_keychain "$(oauth_blob B)"
  write_identity bob@example.com
  run "$CLSW" save bob
  [ "$status" -eq 0 ]

  fake_claude_running 4242 "claude" "CLAUDE_CONFIG_DIR=/tmp/somewhere"
  run "$CLSW" use alice
  [ "$status" -eq 0 ]

  fake_claude_running 4343 "claude"
  run "$CLSW" use bob
  [ "$status" -eq 1 ]
  assert_contains "$output" "pid 4343"
}

@test "an empty CLAUDE_CONFIG_DIR still counts as the global login" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 4242 "claude" "CLAUDE_CONFIG_DIR="
  run "$CLSW" use alice
  [ "$status" -eq 1 ]
}

@test "the npm build of Claude Code is detected too" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 777 "node /usr/lib/node_modules/@anthropic-ai/claude-code/cli.js"
  run "$CLSW" use alice
  [ "$status" -eq 1 ]
  assert_contains "$output" "pid 777"
}

@test "unrelated processes mentioning claude are ignored" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  fake_claude_running 11 "vim claude.md"
  fake_claude_running 12 "bash /usr/local/bin/claudeswitch ensure"
  fake_claude_running 13 "/opt/claude-tools/run"
  run "$CLSW" use alice
  [ "$status" -eq 0 ]
}

@test "ensure without a terminal refuses and leaves stdout empty" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  mkdir -p "$HOME/repo"
  run "$CLSW" link alice "$HOME/repo"
  [ "$status" -eq 0 ]
  fake_claude_running 4242 "claude"

  run bash -c "'$CLSW' ensure '$HOME/repo' 2>/dev/null </dev/null"
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  [ "$(cat "$CREDS_FILE")" = "$(oauth_blob B)" ]
}

@test "add of a blob profile is refused while claude runs" {
  make_profile alice A alice@example.com
  fake_claude_running 4242 "claude"
  run "$CLSW" add bob </dev/null
  [ "$status" -eq 1 ]
  assert_contains "$output" "add --isolated bob"
}

@test "doctor warns when several profiles share the global login" {
  make_profile alice A alice@example.com
  make_profile bob B bob@example.com
  run "$CLSW" doctor
  assert_contains "$output" "several profiles share the global login (alice, bob)"

  run "$CLSW" isolate alice
  [ "$status" -eq 0 ]
  run "$CLSW" doctor
  assert_not_contains "$output" "several profiles share the global login"
}
