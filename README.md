# 2-Way Set-Associative Write-Back Cache

A synthesizable Verilog implementation of a small blocking L1 data cache with a self-checking testbench.

## Project Structure

```text
.
├── cache_2way.v
└── tb_cache_2way.v
```

- `cache_2way.v` - Cache RTL implementation.
- `tb_cache_2way.v` - Testbench with simulated main memory and randomized verification.

## Architecture

```text
                    CPU
                     |
                     v
              +-------------+
              |  2-Way L1   |
              |    Cache    |
              |             |
              | Tag / Valid |
              | Dirty / LRU |
              | Data Array  |
              +------+------+
                     |
                  Hit / Miss
                     |
                     v
                Main Memory
```

## Configuration

| Parameter | Value |
|---|---:|
| Address width | 32 bits |
| Data width | 32 bits |
| Sets | 4 |
| Ways | 2 |
| Words per line | 4 |
| Cache line size | 16 bytes |
| Cache capacity | 128 bytes |
| Replacement | LRU |
| Write policy | Write-back |
| Write miss | Write-allocate |

## Address Format

```text
31                         6 5      4 3      2 1      0
+---------------------------+--------+--------+--------+
|            TAG            |  SET   |  WORD  |  BYTE  |
+---------------------------+--------+--------+--------+
          26 bits              2 bits   2 bits  2 bits
```

## Operation

### Read Hit

The tag matches a valid cache line and the requested word is returned directly from the cache.

### Read Miss

```text
CPU Request
    |
    v
Tag Lookup
    |
    +---- Hit ----> Return Data
    |
    +---- Miss
           |
           v
      Check Victim
        /       \
    Clean       Dirty
      |           |
      |       Write Back
      |           |
      +-----+-----+
            |
            v
         Refill
            |
            v
        Return Data
```

### Write Hit

The requested word is updated in the cache and the line is marked dirty.

### Write Miss

The cache uses write-allocate: the missing line is refilled first, then the requested word is updated.

### Replacement

When both ways of a set are occupied, the LRU bit selects the victim way.

## Verification

The testbench verifies:

- Cold miss and cache-line refill
- Read hits
- Multiple words within a cache line
- Write hits
- 2-way conflict handling
- Dirty-line eviction and write-back
- LRU replacement
- Randomized read/write traffic
- Returned data against a reference memory model
- Error counting

The testbench also reports total accesses, hits, misses, hit rate, writebacks, and errors.

## Simulation

### Vivado

1. Add `cache_2way.v` to **Design Sources**.
2. Add `tb_cache_2way.v` to **Simulation Sources**.
3. Set `tb_cache_2way` as the simulation top.
4. Run **Behavioral Simulation**.
5. Check the Tcl console for `CACHE TESTS PASSED` and `Errors = 0`.

## Key Concepts

- 2-way set associativity
- Tag and valid-bit lookup
- Dirty-bit management
- Write-back and write-allocate
- Cache-line refill
- Dirty eviction
- LRU replacement
- Blocking cache control
- Self-checking verification
- Randomized testing

## Limitations

- Blocking cache
- One request at a time
- No pipelined lookup
- No burst memory interface
- No byte-enable support

## Resume Description

**2-Way Set-Associative Write-Back Cache — Verilog**

Designed and verified a blocking 2-way set-associative L1 cache with write-back/write-allocate policies, valid and dirty bits, LRU replacement, cache-line refill, dirty eviction, and randomized self-checking verification.
