## Buffered Reading and Sans-IO

Okay, so I read 60 bytes into the buffered reader.
```
buf:[60]u8 = .{0x0A ** 60};
```

Then, we feed this buffer into h2:
```
h2.recv(buf[0..60]);
```
H2 runs and consumes some amount of this buffer:
```
const consumed = h2.recv(buf[0..60]);
```
If consumed == buf.len, call the buffered reader to read more:
```
if consumed == buf.len {buf_reader.read(buf);}
```
else there's still more in the buffer to process, call h2 with it:
```
const consumed = h2.recv(buf[consumed..]);
```

if consumed == 0, then we had insufficient bytes to process for this tick.
Call the buffer to read more:
```
  //I need to somehow read new data from the tcp buffer into this buffered reader.
  //While not overwriting the data already there.(it could be as long as the buffer).
  //A
```

### Problems
In simple terms, this is the problem:

I have a buffer of len 128
[->128<-]

I read 76 bytes and the h2 processes 70 bytes of them:
[.......->(6 bytes left)<-....(52 bytes)..]
       ^
Now, H2 is called with the new buffer starting from 70..76

[......->   6 bytes  <-46 bytes of garbage <-]
       ^ - h2 called with this
       
h2 returns 0 and asks for more bytes to be read:

Unfortunately, the next viable frame is 100 bytes long:
[.....->6 bytes <-...46]

If we were at the start, we could read the entire thing. 
But here, there's (nothing?)




[     4096   |8 ] [ 1024 |    4096    ]

const end = minimum(cur+len, buf_size);

===========================================================================================================
[10|8|  | 10 ][        4096    |    ]


[8 bytes for the header | 60 bytes for the body]==[8 bytes][40 bytes]==[8 bytes, 4050 bytes]


read(socket, 4096) [128 bytes]
