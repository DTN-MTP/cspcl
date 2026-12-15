# Hardware-in-the-loop tests (PolarFire SoC)

`run-polarfire.sh` runs the riscv64 builds from CI on two real PolarFire SoC
boards:

1. **Unit tests:** every `test_*` binary from the `cspcl-riscv64` artifact runs on each board.
2. **Interop:** a picoD3TN node runs on each board, node E (CSP 5, `dtn://e.dtn/`) and node F (CSP 6, `dtn://f.dtn/`). `tests/interop/test-picod3tn-basic.sh` sends a bundle in each direction over CSPCL, with zmqhub as the transport and the broker on the machine running the script.

```
 runner host (BROKER_ADDR)  ── zmqhub broker :6000/:7000
        │ ssh/scp
   ┌────┴─────┐
  pf1        pf2
  node E     node F
  CSP 5      CSP 6
```

In CI, the `hil-polarfire` job runs it on a self-hosted runner labelled
`polarfire`, after `build-riscv64` and `build-picod3tn-riscv64`. Because the
repository is public, the job never runs for pull requests from forks.

## Requirements

**On the runner host:**
- `python3` with `pyzmq`, for `tools/zmqhub_broker.py`
- `ssh` and `scp`, with hosts `pf1` and `pf2` (or `NODE_E_HOST` and `NODE_F_HOST`) that log in **without a prompt**, e.g. with a key and `BatchMode` in `~/.ssh/config`
- an address `BROKER_ADDR` that both boards can reach on TCP 6000 and 7000

**On each board:**
- riscv64 Linux
- a user **dedicated to these tests**. The script kills that user's `picod3tn` and `aapctl` processes and deletes its `~/cspcl-ci` before each run.
- outbound TCP to `BROKER_ADDR`

The binaries are fully static, so the boards need nothing else installed.

## Running it by hand

```bash
# artifacts downloaded from a CI run, or built with tools/build-riscv64.sh
# and tools/build-picod3tn-riscv64.sh
./tests/hil/run-polarfire.sh path/to/cspcl-riscv64 path/to/picod3tn-riscv64
```

| Variable | Default | Meaning |
|---|---|---|
| `NODE_E_HOST` / `NODE_F_HOST` | `pf1` / `pf2` | ssh hosts of the two boards |
| `BROKER_ADDR` | `10.77.0.1` | address the broker binds to and the boards connect to |
| `RUN_ID` | `run-<date>-<pid>` | run directory on the boards (`~/cspcl-ci/$RUN_ID`) |
| `LOG_DIR` | `./hil-logs` | logs: broker, each node, each unit test, the interop test |
| `RUN_UNIT_TESTS` | `1` | `0` skips the unit tests |
| `UNIT_TIMEOUT` | `300` | seconds allowed per unit test binary |

The boards are cleaned up on exit, pass or fail: the nodes are stopped, their
logs are copied to `LOG_DIR`, and the run directory is deleted.

## How the interop test reaches the boards

`tests/interop/lib-picod3tn.sh` takes `PICOD3TN_BACKEND=ssh`. The node names
become ssh hosts, and each command runs in `PICOD3TN_SSH_DIR` on the board,
after sourcing the `env.sh` that `run-polarfire.sh` writes there. That file
puts `picod3tn` and `aapctl` on `PATH` and sets `AAPCTL_CONNECT` and the
`PICOD3TN_*` variables. The default backend is still `docker`, so the
Docker-based interop tests are unchanged.
