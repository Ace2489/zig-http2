## Error Handling
HTTP/2 frame....

It is possible that an endponit will encounter frames that would cause multiple errors.
Implementations MAY discover multiple errors during processing, but they shoul...
-> so only call this once per connection and/or stream <-
The first stream ...
In comparision, the protocol permits multiple GOAWAY frames, 
though and endpoint SHOULD report just one type of connection error unless an error is encountered during graceful shutdown.
-> Hmm, so shutting down is one error(error_type = 0x00), and any other error encountered is an additional error <-
If this occurs, an endpoint MAY send an additional GOAWAY frame with the new error code, in addition to any prior GOAWAY that contained NO_ERROR.
-> Yep, just what I thought <-

If an endpoint detects multiple different errors, it MAY choose to report any one of those errors.
If a frame causes a connection error, that error MUST be reported.
Additionall, an endpoint MAY use any applicable error code when it detects an error condition;
a generic error code can always be used in place of more specific error codes.

### Connection Error Handling
An endpoint that encoutners a connection error SHOULD first send a GOAWAY frame with the stream identifier of the last stream that it successfully received from its peer.
... After sending the GOAWAY frame for an error condition, the endpoint MUST close the connection. -> It says close, but it does not say immediately <-

An endpoint MAY choose to treat a stream error as a connection error.
Endpoints SHOULD send a GOAWAY frame when ending a connection, providing that circumstances permit it.

### Stream Error Handling
A stream error is an error related to a specific stream that does not affect processing of other streams.

An endpoint that detects a stream error sends a RST_STREAM frame that contains the stream identifier of the stream where the error occured.
The RST_STREAM frame includes an error code...

A RST_STREAM is th last frame that an endpoint can send on a stream.
The peer that sends the RST_STREAM frame MUST be prepared to receive any frames that were sent or enqueued for sending by the remote peer.->Timers, again <-
These frames can be ignored, except where they modify connectino state ...

Normally, an endpoint SHOULD NOT send more that one RST_STREAM frame for any stream.
However, an endpoint MAY send additional RST_STREAM frames if it receives frames on a closed stream after more than a roundtrip time.
...







## GOAWAY
The Goaway frame is used to initiate shutdown of a connectino or to signal serious error conditions.
GOAWAY allows an endpoint to gracefully stop accepting new streams while still finishing processing of previously established streams...

There is an inherent race condition between an endpoint starting new streams and the remote peer sending a GOAWAY frame.
To deal with this...

A GOAWAY frame might not immediately precede closing of the connection -> What do you mean? <-
A receiver of a GOAWAY that has no more use of the connection SHOULD still send a GOAWAY before terminating the connection.
->>
If I'm undesrstanding this correctly, in certain scenarios, a GOAWAY might be sent without closing the connection.
In this case, the receiving party SHOULD still send a GOAWAY before terminating the connection.
But how could we have a GOAWAY without terminating the connection? 
<<-

The GOAWAY frame applies to the connection, not a specific stream.
An endpoint MUST treat a GOAWAY frame with a stream identifier other that 0x00 as a connection error of type PROTOCOL_ERROR.

The last stream identifier in the GOAWAY frame contains the highest-numbered stream identifier for whihc the sender of the GOAWAY has taken some action on or might yet take action on ->Ahh, queued<-
...The last stream identifer can be set to 0 if no streams were processed.

If a connection terminates without a GOAWAY frame, 
the last stream identifier is effectively the highest possible stream identifier.
->>
Hmm, what? 
Does this mean that if a connection is closed without a GOAWAY frame, 
the peer has to essentially assume that all bets are off, 
and that all streams were processed.
I suppose this would help with eliminating duplicate requests, or acknowledging invalid states.
<<-
On streams with lower- or equal-numbered identifiers that were not closed completely prior to the connection being closed,
...

Activity on streams numbered lower than or equal to the last stream identifier might still complete successfully.
The sender of a GOAWAY frame might gracefully shut down a connection by sending a GOAWAY frame,
maintaining the connection in an "open" state until all in-progress streams complete.
-> So this is GOAWAY in the case of graceful shutdown <-

An endpoint MAY send multiple GOAWAY frames if circumstances change...
->>
So, the endpoint might encournter an error while gracefully shutting down, 
and needs to make sure that the new goaway frame doesn't have a higher last stream identififer than the previous one.
Also, I realise we can't send a lower number either, as that would be "unprocessing" the previous streams.
<<-

A client that is unable to retry requests loses all the requests that are in flight when the server closes the connection.
This is especially true for intermediaries that might not be serving clients using HTTP/2.
A server that is attempting to gracefully shut down a connection SHOULD send an initial GOAWAY frame with the last stream identifier set to 2^31 -1 and a NO_ERROR code.
THis signals to the client that a shutdown is imminent and that intiiating further requests is prohibited.
->>
So essentially what they're saying is this:
- Shutting down a connection abruptly leads to lost requests if the client is unable to retry them elsewhere.
- Instead of shutting down as so, do a graceful shutdown where you signal to the client that you're shutting down, 
  and then allow for processing the already-sent requests while rejecting any new requests.
I wonder, is a GOAWAY with no_error and a last stream identifier less that 2^31-1 an error?
<<-
After allowing time for any in-flight stream creation(at least one round-trip time), the server MAY send another GOAWAY frame with an updated last stream identifier.
This ensures that a connection can be cleanly shutdown without losing any requests.
-> How long do we wait? What is one round trip? <-

After sending a GOAWAY frame , the sender can discard frames for streams initiated by the receiver with ids hihger than the identified last stream.
However, any frames that alter connection state cannot be completely ignored.-> Bruh <-



## RST_STREAM
The RST_STREAM frame fully terminates the referenced stream and causes it to enter the "closed" state.


