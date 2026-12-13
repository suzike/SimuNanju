function [order, stats] = siftOrder(order, esrc, edst, layerN, L, maxSweeps, maxLayer, pins)
%SIFTORDER Reorder one layer against BOTH fixed neighbours of the expanded DAG.
%   cost(i,j) is the number of inversions paid if vertex i precedes j. Count
%   multiplicities but never count a shared endpoint as a crossing. For up to
%   ten vertices, subset DP solves the entire layer exactly. Wider layers use
%   remove-and-insert moves; neither method changes the order on a tie. This
%   optimises the layered graph, not the final routed lines on the canvas.
arguments
    order cell
    esrc
    edst
    layerN
    L (1,1) double {mustBeInteger,mustBeNonnegative}
    maxSweeps (1,1) double {mustBeInteger,mustBeNonnegative} = 4
    maxLayer (1,1) double {mustBeInteger,mustBeNonnegative} = 40
    pins = [] % optional: srcY/dstY per segment; inputs/outputs = [vertex, external port number]
end
stats = struct('crossingsSaved',0,'exactSolves',0,'siftPasses',0,'budgetSkips',0);
if L<1 || maxSweeps==0 || (isempty(pins) && isempty(esrc)), return; end
s=esrc(:); d=edst(:); layerN=layerN(:);
keep=abs(layerN(s)-layerN(d))==1; s=s(keep); d=d(keep);
withPins=~isempty(pins);
if withPins
    sy=pins.srcY(keep); dy=pins.dstY(keep); sy=sy(:); dy=dy(:);
    inputs=pins.inputs; outputs=pins.outputs;
    inLayer=layerN(inputs(:,1)); outLayer=layerN(outputs(:,1));
end
% A segment belongs to one layer boundary. The SAME boundary is used when
% optimising its lower layer and when optimising its upper layer.
reverse=layerN(s)>layerN(d); tmp=s(reverse); s(reverse)=d(reverse); d(reverse)=tmp;
if withPins
    tmp=sy(reverse); sy(reverse)=dy(reverse); dy(reverse)=tmp;
end
[boundary,perm]=sort(layerN(s)); s=s(perm); d=d(perm);
if withPins, sy=sy(perm); dy=dy(perm); end
offset=zeros(L,1);
if ~isempty(boundary), offset(2:end)=cumsum(accumarray(boundary,1,[L-1 1])); end
pos=zeros(numel(layerN),1);
for l=1:L, pos(order{l})=1:numel(order{l}); end
for sweep=1:maxSweeps
    changed=false;
    if mod(sweep,2), visit=1:L; else, visit=L:-1:1; end
    for l=visit
        vertices=order{l}; k=numel(vertices);
        if k<2, continue; end
        left=[]; right=[];
        if l>1, left=offset(l-1)+1:offset(l); end
        if l<L, right=offset(l)+1:offset(l+1); end
        % Bound memory even for a small layer adjacent to a huge fanout. No
        % edge-by-edge crossing matrix is formed, including on skipped layers.
        nin=[]; nout=[];
        if withPins, nin=find(inLayer==l); nout=find(outLayer==l); end
        if k>min(maxLayer,64) || numel(left)+numel(right)+numel(nin)+numel(nout)>8192
            stats.budgetSkips=stats.budgetSkips+1; continue
        end
        a=pos(s(left)); b=pos(d(right));
        if withPins
            % Same block, different pins: rank by the actual port row. Equal
            % rows (including the same physical port) remain tied.
            a=peerRanks(a,sy(left)); b=peerRanks(b,dy(right));
        end
        C=pairCost(pos(d(left)),a,k) + pairCost(pos(s(right)),b,k);
        if withPins
            % Separate fixed external terminal banks. No invented wire between
            % a boundary terminal and a vertex it does not directly connect to.
            C=C+pairCost(pos(inputs(nin,1)),inputs(nin,2),k) ...
               +pairCost(pos(outputs(nout,1)),outputs(nout,2),k);
        end
        old=sum(triu(C,1),'all');
        if old==sum(triu(min(C,C.'),1),'all'), continue; end
        if k<=10
            seq=exactOrder(C); stats.exactSolves=stats.exactSolves+1;
        else
            seq=insertOrder(C); stats.siftPasses=stats.siftPasses+1;
        end
        saved=old-sum(triu(C(seq,seq),1),'all');
        if saved>0
            order{l}=reshape(vertices(seq),size(vertices));
            pos(order{l})=1:k; changed=true;
            stats.crossingsSaved=stats.crossingsSaved+saved;
        end
    end
    if ~changed, break; end
end
end

function r=peerRanks(position,y)
if isempty(position), r=zeros(0,1); return; end
[~,~,r]=unique([position(:) y(:)],'rows');
end

function C=pairCost(local,peer,k)
if isempty(local), C=zeros(k); return; end
[~,~,col]=unique(peer(:));
w=accumarray([local(:) col],1,[k max(col)]);
% For every endpoint rank r of i, count endpoints of j STRICTLY above r.
C=w*(cumsum(w,2)-w).';
C(1:k+1:end)=0;
end

function seq=exactOrder(C)
k=size(C,1); bits=2.^(0:k-1); masks=(0:2^k-1).';
inside=false(numel(masks),k);
for j=1:k, inside(:,j)=bitand(masks,bits(j))~=0; end
append=double(inside)*C; len=sum(inside,2);
best=inf(size(masks)); best(1)=0; last=zeros(size(masks));
for n=1:k
    ids=find(len==n);
    for j=k:-1:1
        cur=ids(inside(ids,j)); prev=cur-bits(j);
        value=best(prev)+append(prev,j);
        take=value<best(cur); best(cur(take))=value(take); last(cur(take))=j;
    end
end
seq=zeros(1,k); idx=numel(masks);
for n=k:-1:1, j=last(idx); seq(n)=j; idx=idx-bits(j); end
end

function seq=insertOrder(C)
k=size(C,1); seq=1:k;
% Only pairs crossed by the moving vertex change their relative order.
for v=1:k
    i=find(seq==v,1); left=seq(i-1:-1:1); right=seq(i+1:end);
    delta=[fliplr(cumsum(C(v,left)-C(left,v).')), 0, cumsum(C(right,v).'-C(v,right))];
    [gain,to]=min(delta);
    if gain<0
        seq(i)=[]; seq=[seq(1:to-1) v seq(to:end)];
    end
end
end
