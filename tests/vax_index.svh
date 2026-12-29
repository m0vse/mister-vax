// Both destinations, five-register, autoincrement and literal sources.
        for(integer i=0;i<2;i=i+1) begin
            check_index(3,1,5,4,2,i);
            check_index(-2,-7,3,12,4,i,1);
            check_index(4,-7,3,12,4,i,1);
            check_index(6,2,6,7,8,i,2);
            check_index(1,2,6,7,8,i,2);
            check_index(-1,0,5,3,-4,i);
            check_index(6,0,5,-7,4,i);
            check_index(-4,-4,-1,-2,0,i);
            check_index(-1,-4,-1,4,1,i);
            check_index(0,0,0,0,123,i);
            check_index('h80000000,1,2,1,0,i);
            check_index('h7fffffff,-4,-2,2,1,i);
            check_index('h80000000,'h80000000,'h7fffffff,1,0,i);
            check_index('h7fffffff,'h80000000,'h7fffffff,-1,0,i);
            check_index('h40000001,0,'h7fffffff,4,0,i);
            check_index(-12345,-15000,12,-123456,77,i);
        end
