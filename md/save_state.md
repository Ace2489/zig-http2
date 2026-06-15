## 2026-06-04T17.07.00
Signing off now.
When I get back, I need to explore the ways of dealing with tcp reads which are bigger than a buffer because they don't start from idx 0:
- Virtual Memory wraparound.
- Iovecs and Posix Iovec.
- Ring buffer in userspace.
- Doing `memcpy`s, but only when this condition is applicable.


## 2026-06-05T10.17.27
Continuing from the previous state
