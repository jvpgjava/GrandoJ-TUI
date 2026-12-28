#!/usr/bin/env python3
"""Benchmark reproduzível do GrandoJ TUI (Linux).

Mede startup (mediana/p95), RSS/PSS ocioso e CPU ociosa de cenários
sem LSP: --clean, padrão, layout IDE aberto, modo Lite e 100 buffers
pequenos. Compara com o orçamento declarado em grandoj.perf e sai
com código 1 se algum cenário estourar.

Uso: python3 scripts/grandoj/benchmark.py [--bin build/bin/grandoj]
     [--runs 30] [--runtime runtime]
"""
import argparse
import os
import pathlib
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

BUDGET = {  # espelho de runtime/lua/grandoj/perf.lua (M.budget)
    "clean": (25, 16),
    "padrao": (60, 25),
    "lite": (50, 22),
}
IDLE_CPU_PCT = 1.0
BUFFERS100_RSS_MIB = 40


def stage(binary, runtime, root):
    bindir = root / "bin"
    sharedir = root / "share" / "grandoj"
    bindir.mkdir(parents=True)
    sharedir.mkdir(parents=True)
    shutil.copy(binary, bindir / "grandoj")
    (sharedir / "runtime").symlink_to(runtime.resolve())
    return str(bindir / "grandoj")


def make_env(root, config):
    home = root / "home"
    (home / "config" / "grandoj").mkdir(parents=True)
    (home / "config" / "grandoj" / "grandoj.lua").write_text(config)
    return dict(
        os.environ,
        HOME=str(home),
        XDG_CONFIG_HOME=str(home / "config"),
        XDG_DATA_HOME=str(home / "data"),
        XDG_STATE_HOME=str(home / "state"),
        XDG_CACHE_HOME=str(home / "cache"),
        TERM="xterm-256color",
    )


def cpu_seconds(pid):
    fields = pathlib.Path(f"/proc/{pid}/stat").read_text().split()
    return (int(fields[13]) + int(fields[14])) / os.sysconf("SC_CLK_TCK")


def measure(binp, env, args, runs, settle_lua="vim.wait(4000)"):
    times = []
    for _ in range(runs):
        start = time.perf_counter()
        subprocess.run(
            [binp] + args + ["--headless", "+qa"],
            env=env, capture_output=True, timeout=30, check=True,
        )
        times.append((time.perf_counter() - start) * 1000)
    proc = subprocess.Popen(
        [binp] + args + ["--headless", "-c", f"lua {settle_lua}", "+qa"],
        env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    time.sleep(1.0)
    cpu0, wall0 = cpu_seconds(proc.pid), time.time()
    time.sleep(2.0)
    cpu_pct = (cpu_seconds(proc.pid) - cpu0) / (time.time() - wall0) * 100
    rss = pss = 0.0
    for line in pathlib.Path(f"/proc/{proc.pid}/smaps_rollup").read_text().splitlines():
        if line.startswith("Rss:"):
            rss = int(line.split()[1]) / 1024
        elif line.startswith("Pss:"):
            pss = int(line.split()[1]) / 1024
    proc.wait()
    times.sort()
    return {
        "median_ms": statistics.median(times),
        "p95_ms": times[max(0, int(len(times) * 0.95) - 1)],
        "rss_mib": rss,
        "pss_mib": pss,
        "cpu_pct": cpu_pct,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", default="build/bin/grandoj")
    parser.add_argument("--runtime", default="runtime")
    parser.add_argument("--runs", type=int, default=30)
    opts = parser.parse_args()
    if opts.runs < 30:
        print("aviso: menos de 30 repetições, mediana menos confiável")

    failures = []
    with tempfile.TemporaryDirectory(prefix="grandoj-bench-") as tmp:
        root = pathlib.Path(tmp)
        binp = stage(pathlib.Path(opts.bin), pathlib.Path(opts.runtime), root / "stage")
        scenarios = [
            ("clean", ["--clean"], "return { splash = false }\n", None),
            ("padrao", [], "return { splash = false }\n", None),
            ("layout", [], "return { splash = false }\n",
             "require('grandoj.ui.layout').open_sidebar(); vim.wait(4000)"),
            ("lite", [], "return { splash = false, mode = 'lite' }\n", None),
        ]
        print(f"binário: {opts.bin} | repetições: {opts.runs} | cache quente, sem LSP")
        for name, args, config, settle in scenarios:
            env = make_env(root / name, config)
            result = measure(binp, env, args, opts.runs, settle or "vim.wait(4000)")
            print(
                f"{name}: startup mediana {result['median_ms']:.1f} ms "
                f"p95 {result['p95_ms']:.1f} ms | RSS ocioso "
                f"{result['rss_mib']:.1f} MiB PSS {result['pss_mib']:.1f} MiB | "
                f"CPU ociosa {result['cpu_pct']:.2f}%"
            )
            if name in BUDGET:
                max_ms, max_rss = BUDGET[name]
                if result["median_ms"] > max_ms or result["rss_mib"] > max_rss:
                    failures.append(
                        f"{name} estourou orçamento ({max_ms} ms/{max_rss} MiB)")
            if result["cpu_pct"] > IDLE_CPU_PCT:
                failures.append(f"{name} CPU ociosa acima de {IDLE_CPU_PCT}%")

        # 100 buffers pequenos abertos (só RSS; startup já medido acima)
        files = []
        buffers_dir = root / "buffers"
        buffers_dir.mkdir()
        for i in range(100):
            path = buffers_dir / f"arquivo-{i:03d}.txt"
            path.write_text("linha de exemplo\n" * 20)
            files.append(str(path))
        env = make_env(root / "buffers-env", "return { splash = false }\n")
        result = measure(binp, env, files, 1)
        print(f"100 buffers: RSS ocioso {result['rss_mib']:.1f} MiB "
              f"PSS {result['pss_mib']:.1f} MiB | CPU ociosa {result['cpu_pct']:.2f}%")
        if result["rss_mib"] > BUFFERS100_RSS_MIB:
            failures.append(f"100 buffers acima de {BUFFERS100_RSS_MIB} MiB")

    if failures:
        print("ORÇAMENTO ESTOURADO: " + "; ".join(failures))
        return 1
    print("orçamento: dentro do declarado")
    return 0


if __name__ == "__main__":
    sys.exit(main())
