// Common architectural cases. Dest 0 is R2, 1..3 select VA 64..66.
        add_interlocked(0,'h7fff,1,10);
        add_interlocked(1,'hffff,1,5);
        add_interlocked(3,'h8000,'hffff,3);
        add_interlocked(2,1,1,0);
