$ErrorActionPreference = "Stop"

@'
#include <stdint.h>
#include <stdio.h>
extern uint64_t spur_win_e2e_sum(uint64_t limit);
/* seed-v4 lowers Win64 switchStack to spur_runtime_ctx_switch until seed-v5 includes isWin64X86Triple. */
void spur_runtime_ctx_switch(void *from, void *to) {
  (void)from;
  (void)to;
}
int main(void) {
  uint64_t result = spur_win_e2e_sum(100);
  printf("spur_win_e2e_sum(100)=%llu\n", (unsigned long long)result);
  return result == 5050 ? 0 : 1;
}
'@ | Set-Content -Encoding Ascii "$env:RUNNER_TEMP\win_spur_driver.c"

clang --target=x86_64-pc-windows-msvc -O2 -x ir -c "$env:RUNNER_TEMP\win-spur-ir\win_spur_e2e.ll" -o "$env:RUNNER_TEMP\win_spur_e2e.obj"
if ($LASTEXITCODE -ne 0) { throw "clang failed assembling win_spur_e2e.ll" }
clang --target=x86_64-pc-windows-msvc -O2 -x ir -c "$env:RUNNER_TEMP\win-spur-ir\spur_runtime_windows.ll" -o "$env:RUNNER_TEMP\spur_runtime_windows.obj"
if ($LASTEXITCODE -ne 0) { throw "clang failed assembling spur_runtime_windows.ll" }
clang --target=x86_64-pc-windows-msvc -O2 "$env:RUNNER_TEMP\win_spur_driver.c" "$env:RUNNER_TEMP\win_spur_e2e.obj" "$env:RUNNER_TEMP\spur_runtime_windows.obj" -lkernel32 -lws2_32 -o "$env:RUNNER_TEMP\win_spur_e2e.exe"
if ($LASTEXITCODE -ne 0) { throw "clang failed linking win_spur_e2e.exe" }
$out = & "$env:RUNNER_TEMP\win_spur_e2e.exe"
if ($LASTEXITCODE -ne 0 -or $out -ne "spur_win_e2e_sum(100)=5050") { throw "unexpected SPUR output: $out (exit $LASTEXITCODE)" }
