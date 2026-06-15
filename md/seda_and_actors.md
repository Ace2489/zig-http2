
THe staged event-driven architecture refers to an approah to software architecture that decomposes a complex, event-driven application into a set of stages connected by queues.
It avoids the high overhead associated with thread-based concurrency models,->how <-
and decouples event and thread scheduling from application logic.

By performing admission control on each event queue, 
the service can we well conditioned to load, preventing resources from being overcommitted when demand exceeds service capacity.
-> So, essentially break the work down into stages, like a pipeline, and have all the threads move through this pipeline <-


## Actors
