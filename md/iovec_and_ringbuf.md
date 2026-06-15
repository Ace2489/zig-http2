In computing, `vectored I/O`, also known as scatter/gather I/O, is a method of input and output by which a single procedure call sequentially reads data from multiple buffers and writes it to a single data stream(gather), or reads data from a data stream and writes it to multiple buffers(scatter), as defined in a vector of buffers.
...

Vectored I/O has several potential uses:
- Atomicity: If the particular vectored I/O impl supports atomicity, a process can write into or read from a set of buffers to or from a file without risk tat another thread or porces....
- Concatenating data: An application that wants to write non-sequentially placed data in memory can do so using one vectore I/O operation. For example, writing a fixed-size header and it's associated payload that are placed non-sequentially in memory can be done with a single vectored I/O op without first concatenating the data.
- Efiiciency: One vectored I/O...


### Writev and Readv
The `readv` system call reads `iovcnt` buffers from the file associated with the fd into the buffers descbedd by `iov`

## LMAX Disruptor
### Abstract
LMAX was established to create a very high performance financial exchange.
As part of our work to accomplish this goal, we have evaluated several approaches to the design of such a system, but as we bagan to measure these we ran into some fundamental limits with conventional approaches.

Many applications depend on queues to exchange data between processing stages.
Our performance testing showed that the latency costs, when using queues in this way,
were in the same order of magnitude as the cost of IO ops to disk -- dramatically slow.
If there are multiple queues in an end-to-end operation, this will add hundreds of ...

Further investigation and a focus on computer science made us realise that th conflation of concerns inherent in conventional approaches, (e.g queues and processing nodes) leads to contention in multi-threaded implementations,
suggesting that there may be a better approach.

THinking about how modern CPU's work, something we liket ocall "mechanical sympathy",
using good design practices with a strong focuson teasing apart the concerns, 
we came up with a data structure and a pattern of use that we have called the Disruptor.

...These performance improvements represent a step change in the thinking around concurrent programming.
This new pattern is an ideal foundation for any asynchronous event processing architecture where high-throughput and low-latency is requried.
...
The Disruptor is a general-purpose mechanism that solves a complex problem in concurrent programming in a way that maximises performance while being simple to implement.
Although som e of the concepts may seem unusual,
it has been our experience that systems built to this pattern are significantly simpler to implemement than comparable mechanism. 

The Disruptor has significantly less write contention, a lower concurrency overhead, and is more cache-friendly than comparable approaches,
all of whihc results in greater throughput with less jitter at lower latency.
On processors at moderate clock rates, 
we have seen over 25 million messages per second and latencies lower than 50 nanoseconds.
This performance...

### Overview
The Disruptor is the result of our efforts to build the world's highest performance financial exchange at LMAX.
Early designs focused on architectures derived from [[seda]] and [[Actors]], using pipelines for throughput.

### The Complexities of Concurrency
In the context of this document, and computer science in geenral, concurrency means not only that two or more tasks happen in parallel, but also thtat they contend on  access to resources...

COncurrent execution of code is about two things: mutual exclusion and visibility of change.
Mutual exclusion is about managing contende updates to some resource.
Visibility of change is about controlling when such changes are made visible to the other threads.
It is possible to avoid the need for mutula exclusion if you can eliminate the need for contended updates.
If your algorithm can guarante that any given resource is modified by only one thread,
then mutual exclusion is unnecessary.
Read and write operations require that all changes are made visible to other threads.
However, only contended write operations require the mutual exclusion of changes.

THe most costly operation in any concurrnt environment is a contended write access.
To have multiple threads write to the same resource requires complex and expensive coordination.
Typically, this is achieved by employing a locking strategy of some kind.

#### The cost of locks
Locks provide mul...

#### THe cost of CAS
A more efficient alternative to the use of locks can be employed for updating memory when the target of the updateis a single word.
These alternatives are based on the atomic, or interlocked, intstructions implemented in modern processor.s
These are commonly known as CAS ops.
A CAS operation is a special machine-code instructino that allows a word in memroy to be conditionally set as a natomic operation.
For the increment a counter experiment, each thread...

#### Memory Barriers
...
... and "invalidate queues" so that cache coherency protocols can acknowledge invalidation messages quickly for efficiency when a write is about to happen...

A read memory barrier orders load instructions on the CPU that executes it by marking a point in the invaildate queue for changes coming into the cache. This gives it a consistent view of the world for the write operations ordered before the read barrier.

A write barrier orderes store instruction on the CPU that executes it by marking a point in the storre buffer, thus flushing writes out via its cache.
This barrier gives an ordered view of the world of what store operations happen before the write barrier.

...
#### Cache Lines

### Design of the LMAX Disruptor
While trying to address the problems describd above, a design emerged through a rigorous separation of the concerns that we saw as being conflated in queues.
THis approach was combined with a focus on ensuring that any data should be owned by only one thread for write access, therefor eliminating write contention.
That design

#### memory allocation
All the memory for the ring buffer is pre-allocated at start up.
A ring buffer can store either an array of pointers to entries or an array of structures representing the etries.
The limitation of the Java language mean that entries are associated with the ring buffer as pointers to objects.
Each of these entries is typically not the data being passed itself, but a container for it.
This pre-allocation of entries eliminates issues in languages that support garbage collection, since the entries will be reused and live for the duration of the Disruptor instance.
The memory for these entries is allocated at the same time and it is highly likel that it will be laid out contiguously in main memory and so support cache striding.
There is a proposal ...

#### Teasing Apart The Concerns
We saw the following concerns as being onflated in all queue implementations, 
to the extent that this collection of distinct behaviours tends to define the interface that queues implement:
 
On most processors, there is a very high cost for the remainder calculation on the sequence number, whihc determines the slot in the ring. 
This cost can be greatly reduced by making the ring size a power of 2...

As we described earlier, bounded queues suffer from contention at the head and tail of the queue.
THe ring buffer data structure is free from this contention and concurreny primitives because these concerns have been teased out into producer and consumer barriers through which the ring buffer must be accessed. 
The logic...

In most common usage of the Disruptor, there is usually only one producer.
Typical producers are file readers or network listenders.
In cases where there is a single producer there is no contention on sequence/entry allocation.
In more unusual usages where there are multiple producers, 
producers will race one another to claim the next entry in the ring buffer.
Contention on claiming the next available entry can be managed with a simple CAS operation on the sequence number of that slot.

Once a producer has copied the relevant data to the claimed entry it can make it public to consumers by commiting the sequence.
This can be done without CAS by a simple busy spin until...
Then this producer can advance the cursor signifying the next available entry for consumption.
Producers can avoid wrapping the ring by tracking the sequence of consumers as a simple read operation...
