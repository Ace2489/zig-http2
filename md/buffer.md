This approach abuses the OS's MMU.
It completely decouples virtual memory from physical memory.

By mapping the same physical memory to two adjacent virtual memory blocks,
you get a buffer that wraps around physically but appears contiguous to your application.

### Step-by-Step
1. **Allocate Physical Memory**: You ask the OS for a chunk of physical memory.
   This is usually done by creating an anonymous shared memory file descriptor.
   The size must be a strict multiple of the OS page size. Let's assume an allocation of 4KB.
2. **Reserve Virtual Address Space**: You use mmap to request a contiguous block of virtual memory that is twice the size of your physical memory (i.e. 8KB).
   You tell the OS *not* to back this with real memory yet (`PROT_NONE`).
   Let's say the OS gives you address `0x1000` through `0x2FFFF` 
3. **Map The First Half**: You use `mmap` to map your 4KB physical memory fd into the first half of the virtual space. (`0x1000` to `0x1FFF`);
4. **Map The Second Half**: You use `mmap` again to map the *exact same* physical memory file descriptor into the second half of the virtual space(`0x2000`, `0x2FFF`);
   
## Memfd vs Shm_open
### Memfd

`int memfd_create(const char *name, unsigned int flags);`

`memfd_create` creates an anonymous file and returns a file descriptor that refers to it.
The file behaves like a regular file, and so can be modified, truncated, memory-mapped, and so on.
However, unlike a regular file, it lives in RAM and has a volatile backing storage ...

The initial size of the file is set to 0. 
Following the call, the file size should be set using `ftruncate`.
(Alternatively, the file may be populated by calls to ...

The name supplied in `name` is used as a filename and will be displayed as the target of the corresponding symolic link in the directory `/proc/self/fd`.
The displayed name is always prefixed with `memfd`: and only serves for debugging purposes.
Names do not affect the behaviour of the file descriptor, and a such ...


MFD_CLOEXEC ...
MFD_ALLOW_SEALING..
MFD_HUGETLB...
MFD_HUGE..  
...

As its return value, `memfd_create` returns a new file descriptor that can be used to refer to the file.

#### Notes
In the absence of file seaing, processes that communca...

### Shm_Open

Creates and opens a new, or opens an existing shared memory objec.
A posix shared memory object is in effect a handle which can be used by unrelated processes to `mmap` the same region of shared memory.
The `shm_unlink` function performs the converse operation, removing an object per...
