function test_generic_refinements()
%TEST_GENERIC_REFINEMENTS Isolated packing objective portfolio.
sz=[580 140;303 75;324 29;324 29];
x=zeros(4,1); y=zeros(4,1); isolated=[false true true true];
[xp,yp]=simunanju.layout.packIsolatedBlocks(x,y,sz,isolated,24,"perimeter");
[xa,ya]=simunanju.layout.packIsolatedBlocks(x,y,sz,isolated,24,"area");
[xp2,yp2]=simunanju.layout.packIsolatedBlocks(x,y,sz,isolated,24,"perimeter");
assert(isequal([xp yp],[xp2 yp2]));
assert(all(isfinite([xp;yp;xa;ya])));
assertNoOverlap(xp,yp,sz,24); assertNoOverlap(xa,ya,sz,24);
areaP=bboxArea(xp,yp,sz); areaA=bboxArea(xa,ya,sz);
perimP=bboxPerim(xp,yp,sz); perimA=bboxPerim(xa,ya,sz);
assert(areaA<=areaP+1e-9 && perimP<=perimA+1e-9, ...
    'Area/perimeter packing objectives did not provide the intended trade-off.');
fprintf('test_generic_refinements: all assertions passed\n');
end

function assertNoOverlap(x,y,sz,gap)
for a=1:numel(x)-1
    for b=a+1:numel(x)
        ra=[x(a) y(a) x(a)+sz(a,1) y(a)+sz(a,2)];
        rb=[x(b) y(b) x(b)+sz(b,1) y(b)+sz(b,2)];
        overlap=min(ra(3),rb(3))>max(ra(1),rb(1))-gap && ...
            min(ra(4),rb(4))>max(ra(2),rb(2))-gap;
        assert(~overlap,'Isolated blocks overlap after packing.');
    end
end
end

function v=bboxArea(x,y,sz)
w=max(x+sz(:,1))-min(x); h=max(y+sz(:,2))-min(y); v=w*h;
end

function v=bboxPerim(x,y,sz)
w=max(x+sz(:,1))-min(x); h=max(y+sz(:,2))-min(y); v=w+h;
end
