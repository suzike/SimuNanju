function [x,close,touch]=orthogonalConflicts(a,b)
%ORTHOGONALCONFLICTS Price two sets of nonzero orthogonal segments [x y x y].
% Only interior intersections count; reject contacts hidden at a bend or tip.
x=0; close=0; touch=false; if isempty(a)||isempty(b),return;end
lo=min(a(:,1:2),a(:,3:4)); hi=max(a(:,1:2),a(:,3:4));
bl=min(b(:,1:2),b(:,3:4)); bh=max(b(:,1:2),b(:,3:4));
dx=min(hi(:,1),bh(:,1).')-max(lo(:,1),bl(:,1).');
dy=min(hi(:,2),bh(:,2).')-max(lo(:,2),bl(:,2).');
av=lo(:,1)==hi(:,1);bv=(bl(:,1)==bh(:,1)).';
proper=(av~=bv) & min(hi(:,1)-bl(:,1).',bh(:,1).'-lo(:,1))>0.5 & ...
    min(hi(:,2)-bl(:,2).',bh(:,2).'-lo(:,2))>0.5;
x=nnz(proper);
close=sum(dy(av & bv & dx>-5 & dy>0.5))+sum(dx(~av & ~bv & dy>-5 & dx>0.5));
touch=any(dx>=0 & dy>=0 & ~proper,'all');
end
