function [x,y] = packIsolatedBlocks(x,y,sz,isolated,gap,objective)
%PACKISOLATEDBLOCKS Place graph-isolated blocks in the compact free space.
% Connected geometry is fixed. Portless documentation blocks, annotations
% rendered as blocks, and unrelated toolbox controls have no signal routes, so
% moving them changes neither line topology nor endpoint semantics. Try the
% outside rows and existing vertical bands and choose the smallest final
% bounding rectangle for each block, preserving elementwise determinism.
arguments
    x (:,1) double {mustBeReal,mustBeFinite}
    y (:,1) double {mustBeReal,mustBeFinite}
    sz (:,2) double {mustBeReal,mustBeFinite,mustBeNonnegative}
    isolated (:,1) logical
    gap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 8
    objective (1,1) string {mustBeMember(objective,["perimeter","area"])} = "perimeter"
end
n=numel(x);
if numel(isolated)~=n || numel(y)~=n || size(sz,1)~=n
    error('simunanju:layout:PackIsolated','Input lengths must match.');
end
ids=find(isolated);
fixed=find(~isolated);
if isempty(ids) || isempty(fixed), return; end
rect=[x(fixed),y(fixed),x(fixed)+sz(fixed,1),y(fixed)+sz(fixed,2)];
area=sz(ids,1).*sz(ids,2);
[~,ord]=sortrows([-area,y(ids),x(ids),ids]);
for q=reshape(ord,1,[])
    i=ids(q); w=sz(i,1); h=sz(i,2);
    xs=unique([min(rect(:,1));max(rect(:,3))+gap;rect(:,3)+gap;rect(:,1);x(i)],'stable');
    ys=unique([min(rect(:,2));max(rect(:,4))+gap;rect(:,4)+gap;rect(:,2);y(i)],'stable');
    best=[inf inf inf inf inf inf]; bestPos=[x(i) y(i)];
    for xc=reshape(xs,1,[])
        for yc=reshape(ys,1,[])
            if overlaps([xc yc xc+w yc+h],rect,gap), continue; end
            allRect=[rect;xc yc xc+w yc+h];
            width=max(allRect(:,3))-min(allRect(:,1));
            height=max(allRect(:,4))-min(allRect(:,2));
            if objective=="area"
                score=[width*height,width+height,width,height,yc,xc];
            else
                % Perimeter avoids both extremes: an area-only objective
                % prefers a very wide single row, while width-only stacking
                % can make an arbitrarily tall document strip.
                score=[width+height,width*height,width,height,yc,xc];
            end
            if lexLess(score,best)
                best=score; bestPos=[xc yc];
            end
        end
    end
    if all(isfinite(best))
        x(i)=bestPos(1); y(i)=bestPos(2);
    end
    rect(end+1,:)=[x(i) y(i) x(i)+w y(i)+h]; %#ok<AGROW>
end
end

function tf=overlaps(r,rects,gap)
tf=any(r(1)<rects(:,3)+gap & r(3)>rects(:,1)-gap & ...
    r(2)<rects(:,4)+gap & r(4)>rects(:,2)-gap);
end

function tf=lexLess(a,b)
i=find(a~=b,1);
tf=~isempty(i) && a(i)<b(i);
end
