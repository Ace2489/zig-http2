## Intro
The happy path is working fine:
- Start a connection and listen on the socket.
- Send some preface bytes and get a preface response.
- Receive a SETTINGS frame and send an ACK.


## Error Paths (Not yet Implemented)
- Send a non-SETTINGS frame when we're expecting a SETTINGS frame.
- Send data which is fragmented across two reads to test the buffering.
- Trigger all the existing connection errors and loop control.


2026-06-15T01.28.03
Goals for this session(~4 hours):
- Stream-level errors.
- Stream state machine and multiplexing on a TCP connection.
- Header compression(I highly doubt I'm going to get to this, but let's see).
