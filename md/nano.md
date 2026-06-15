Most values in SETTINGS benefit from or require an understanding of
when the peer has received and applied the changed parameter values.
In order to provide such synchronisation timepoints,
the recipient of a SETTINGS frame in which the ACK flag is not set MUST apply the updated settings as soon as possible.
->Interesting, I thought that the  as soon as possible applied to the ACK, but this is fine<-
SETTINGS frames are acknowledged in the order in which they are received.

->>So, when an endpoint receives a frame without the ACK set(interesting how they define it as this, but that makes sense),
it must process it as soon as possible.
It also acknowledges the settings in the order that they are received, e.g for S1 and S2, it will ACK S1 and then S2.
(Why is this notable? Why would this not be the case? Why are they pointing it out? Is there something I'm missing?)<<-

The values in the SETTINGS frame MUST be processed in the order they appear,
with no other frame processing between values.
Unsupported settings MUST be ignored. -> I assume this refers to the settings in the payload, not the whole frame <-
Once all values have been processed, the recipient MUST immediately emit a SETTINGS frame with the ACK flag set.
->They use immediately. Of course we were going to send it ... well, I guess some people might have deferred it.<-

Upon receiving a SETTINGS frame with the ACK flag set,
the sender of the altered settings can rely on the values from the oldest unacknowledged SETTINGS frame having been applied.
-> Oh wow, there can be multiple unacknowledged SETTINGS frames in flight or being processed at some point in time <-
-> I suppose that's why they enforce that the frames have to be acknowledged in the order that they were received <-

->>
Okay, so when a peer receives a SETTINGS frame, it has to process the entries sequentially as a transaction.
Unsupported entries in the payload are to be ignored.
Immediately after processing entries, the recipient has to send an ack

I guess this is important because processing a SETTINGS frame implies that you are now operating with those settings.
And ACKing allows the peer to immediately match to operate with the same settings.
More specifically, it is done to make sure that at every point in time, both peers are on the same config(except during the handshake):

- At time t, both peers P1 and P2 have setting S configured.
- P1 sends a new SETTINGS config for S2, but continues using the older S config.
- P2 already had frames F1, F2, and F3 in flight for P1, so P1 processes them and responds according to S when it receives them at t(x).
- P1 also sends frames F4, F5, F6, and F7 as responses or new frames to P2.
- At time t1, P2 receives the SETTINGS for S2,
    but already had other frames from P1 - F(x), F(y), and F(z) - waiting to be processed or being processed.
    It processes and sends responses based on S.
- At time t2, P2 finally gets around to processing the SETTINGS for S2.
- It goes through each entry and updates its corresponding config or ignores it.
- Time t3, P2 is now on S2. It must immediately ACK the SETTINGS frame before processing F4, F5, F6, and F7.
- After ACKing, it processes F4... with the setting S2 and sends responses.
- Time t4, P1 receives the ACK and adjusts to S2. Both endpoints are now on S2, and P1 processes responses from P2.
<<-

If the sender of a SETTINGS frame does not receive an acknowledgement within a reasonable amount of time,
it MAY issue a connection error of type SETTINGS_TIMEOUT.
In setting a timeout, some allowance needs to be made for processing delays at the peer;
a timeout that is solely based on the round-trip time between endpoints might result in spurious errors.

->>
    So, we are allowed to timeout if the recipient does not ACK within some amount of time.
    But how much time is enough to determine this?
    We cannot use the messages received as a measure to tell because those might have been sent before and held by network delays or similar.
    Some implementations might decide to block infinitely.
    How much time is enough time?
<<-



///
The settings frame conveys configuration parameters that affect how endpoints communicate, such as preferences and constraints on peer behaviour.
...

Settings are not negotiated; they describe the characteristics of the sending peer, which are used by the receiving peer.
-> Oh wow.... At time t, each endpoint has two pairs of settings - one for itself and one for the peer <-
-> "Used by the receiving peer". This is interesting. I would think that it would be the other way around <-
-> - it describes the receiver and the sender uses it. So, how does that work? <-
Different values for the same setting can be advertised by each peer. -> yep <-
For example, a client might set a high initial flow-control window, whereas a server might set a lower value to conserve resources.

->>
So, each endpoint has its own settings, and the peer respects that.
In this way, it's not a connection-level config shared but a pair of preferences for each peer in a connection.
Very different from what I originally thought.
So, they can be seen as this Settings{self_settings, peer_settings}.
But this then raises new concerns of settings that are "shared" among endpoing, e.g MAX_CONCURRENT_STREAMS;

If P1 sets 50 and P2 sets 75, and we consider that a stream is a bidirectional channel between two endpoints,
what do we do with the rest of the 25 streams when they try to connect to each other?
Ans: It's complicated.
My understanding is this:
This setting limits the max concurrent streams a peer can have in flight to the sender of this config.
So,
<<-

A SETTINGS frame MUST be sent by both endpoints at the start of a connection and MAY be sent at any ...

Each parameter in a SETTINGS frame replaces an existing value for that parameter.
-> Makese sense. It describes what the peer is going to accept from you. You shouldn't be able to touch it. <-
Settings are processed in the order that they appear, and a receiver of a SETTINGS frame does not need to maintain any other state other than the current value of each setting.
Therefore, the value of a SETTINGS parameter is the lat value that is seen by a receiver.

->>
So, the value of a setting is the last seen value for it. (Talking about the value of a setting for the remote peer as stored on the local endpoint)
<<-

ACK: When set, the ACK flag indicates that this frame acknowledges receipt and application of the peer's SETTINGS frame.
When this bit is set, the frame payload of the SETTINGS MUST be empty.
Receipt of a SETTINGS frame with the ACK flag set and a length value other that 0 MUST be treated a connection error of type FRAME_SIZE_ERROR.


->>
So, to ack a SETTINGS frame, we send a SETTINGS frame with the ACK flag set and no payload.
Having a payload *and* the ACK flag set is an error.
It doesn't say anything about SETTINGS frames, or more generally, frames with unknown flags set.
<<-

SETTINGS frames always apply to a connection, never a single stream.
The stream identifier for a SETTINGS frame MUST be zero(0x00).
If an endpoint receives a SETTINGS frame whose Stream Identifier field is anything other tan 0x00,
the endoint MUST respond with a connection error of type PROTOCOL_ERROR.

-> Easy enough. It makes sense that SETTINGS apply to the whole connection, rather than just a stream <-

The SETTINGS frame affects connection state.
A badly formed or incomplete SETTINGS frame MUST be treated as a connection error of type PROTOCOL_ERROR

->>
Badly formed is relatively easy (except for the earlier question about flags)
But what about incomplete? How do you tell if it's incomplete or just delayed due to the network.
I guess you wait for the next frame - if the next frame comes in and this frame is not yet complete, then it's incomplete.
<<-

A SETTINGS frame with a length other than a multiple of 6 octets MUST be treated as a connection error of type FRAME_SIZE_ERROR
