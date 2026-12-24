function [xy,moved] = positionSideFacingLeaves(xy,g,gap)
%POSITIONSIDEFACINGLEAVES Place mirrored source/sink leaves on their wire side.
% A pure source or sink drawn with Orientation='left' has its only usable
% port on the right/left respectively. Put right-side-source leaves to the
% right of a same-side destination and left-side-sink leaves to the left of
% a same-side driver. Internal/cyclic blocks keep the layered solve.
arguments
    xy (:,2) double {mustBeReal,mustBeFinite}
    g
    gap (1,1) double {mustBeReal,mustBeFinite,mustBeNonnegative} = 8
end
n=numel(g.blocks);
if size(xy,1)~=n || isempty(g.edges), moved=0; return; end
sz=g.sz;
types=cellfun(@(b)get_param(b,'BlockType'),g.blocks,'UniformOutput',false);
orient=string(cellfun(@(b)get_param(b,'Orientation'),g.blocks,'UniformOutput',false));
leaf=~ismember(string(types),["Inport","Outport"]) & orient=="left";
moved=0;
% Sinks first: they vacate the column between a controller and its source
% leaf, so the source can take the tight inter-block interval without a
% collision-driven detour.
for pass=1:2
    for i=reshape(find(leaf),1,[])
        if pass==2
            if g.nIn(i)~=0 || g.nOut(i)==0, continue; end
            es=find(g.edges(:,1)==i);
            lower=-inf; upper=inf; targetY=[];
            for e=reshape(es,1,[])
                d=g.edges(e,2); sides=g.inSide{d};
                if ~isempty(sides) && any(sides==2)
                    iu=g.edges(e,3); iv=g.edges(e,4);
                    if iu<=size(g.outPoint{i},1) && iv<=size(g.inPoint{d},1)
                        lower=max(lower,xy(d,1)+sz(d,1)+gap);
                        targetY(end+1)=xy(d,2)+g.inPoint{d}(iv,2)-g.outPoint{i}(iu,2); %#ok<AGROW>
                    end
                elseif ~isempty(sides) && any(sides==1)
                    % A right-facing destination wants its incoming stub from
                    % the left; keep this mirrored source before that edge.
                    upper=min(upper,xy(d,1)-gap);
                end
            end
            if ~isfinite(lower), continue; end
            want=lower;
            if isfinite(upper) && want<=upper, want=min(max(want,lower),upper); end
            wantY=median(targetY); dir=1;
        else
            if g.nOut(i)~=0 || g.nIn(i)==0, continue; end
            es=find(g.edges(:,2)==i);
            drivers=[]; driverY=[];
            for e=reshape(es,1,[])
                s=g.edges(e,1); sides=g.outSide{s};
                if ~isempty(sides) && any(sides==1)
                    iu=g.edges(e,3); iv=g.edges(e,4);
                    if iu<=size(g.outPoint{s},1) && iv<=size(g.inPoint{i},1)
                        drivers(end+1)=xy(s,1)-sz(i,1)-gap; %#ok<AGROW>
                        driverY(end+1)=xy(s,2)+g.outPoint{s}(iu,2)-g.inPoint{i}(iv,2); %#ok<AGROW>
                    end
                end
            end
            if isempty(drivers), continue; end
            want=min(drivers); wantY=median(driverY); dir=-1;
        end
        pos=[want,wantY];
        for attempt=1:120
            r=[pos,pos+sz(i,:)];
            hit=false;
            for j=reshape(setdiff(1:n,i),1,[])
                q=[xy(j,:),xy(j,:)+sz(j,:)];
                if min(r(3),q(3))>max(r(1),q(1))-gap && ...
                        min(r(4),q(4))>max(r(2),q(2))-gap
                    hit=true; break
                end
            end
            if ~hit, break; end
            pos(1)=pos(1)+dir*max(5,round(gap/2));
        end
        if hit
            pos=[want,xy(i,2)];
            for attempt=1:120
                r=[pos,pos+sz(i,:)];
                hit=false;
                for j=reshape(setdiff(1:n,i),1,[])
                    q=[xy(j,:),xy(j,:)+sz(j,:)];
                    if min(r(3),q(3))>max(r(1),q(1))-gap && ...
                            min(r(4),q(4))>max(r(2),q(2))-gap
                        hit=true; break
                    end
                end
                if ~hit, break; end
                pos(1)=pos(1)+dir*max(5,round(gap/2));
            end
        end
        if ~hit && any(pos~=xy(i,:))
            xy(i,:)=pos; moved=moved+1;
        end
    end
end
end
