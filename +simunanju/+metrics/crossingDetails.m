function pairs=crossingDetails(scope,d)
%CROSSINGDETAILS Name the physical limbs from layoutMetrics' optional output.
% Call on the measured diagram before editing or closing it. A shared trunk
% carries all its own downstream pins, a leaf never inherits a sibling's pins.
% Returning means a downstream pin left of its source, NOT an SCC or self-crossing.
scope=getfullname(get_param(scope,'Handle'));
if nargin<2, [~,d]=simunanju.metrics.layoutMetrics(scope); end
pairs=struct('xy',{},'first',{},'second',{},'interface',{},'returning',{},'branched',{});
if isempty(d.pairs),return;end
limbs=cell(numel(d.lines),1);
for i=reshape(unique(d.lineIndex(d.pairs(:))),1,[])
    root=d.tree(i); sp=get_param(d.lines(root),'SrcPortHandle');
    dp=get_param(d.lines(i),'DstPortHandle');
    [label,external,x]=pin(scope,sp);
    sinks=strings(numel(dp),1); returning=false;
    for j=1:numel(dp)
        [sinks(j),port,dx]=pin(scope,dp(j));
        external=external || port; returning=returning || dx<x-0.5;
    end
    parents=zeros(0,1); h=d.lines(i);
    while h>0
        parents(end+1,1)=h; %#ok<AGROW>
        h=get_param(h,'LineParent');
    end
    [found,idx]=ismember(flipud(parents),d.lines);
    assert(all(found) && idx(1)==root,'simunanju:metrics:Stale','The measured line tree has changed.');
    limbs{i}=struct('label',label+" -> "+strjoin(sort(sinks),", "),'interface',external, ...
        'returning',returning,'branched',i~=root || any(get_param(d.lines(root),'LineChildren')>0), ...
        'path',{d.points(idx)},'segment',[]);
end
for k=1:size(d.pairs,1)
    ids=d.pairs(k,:); a=limbs{d.lineIndex(ids(1))}; b=limbs{d.lineIndex(ids(2))};
    a.segment=d.segments(ids(1),1:4); b.segment=d.segments(ids(2),1:4);
    pairs(k,1)=struct('xy',d.xy(k,:),'first',a,'second',b,'interface',a.interface||b.interface, ...
        'returning',a.returning||b.returning,'branched',a.branched||b.branched);
end
end

function [label,external,x]=pin(scope,p)
label="?"; external=false; x=NaN;
if ~isscalar(p)||p<=0,return;end
b=get_param(p,'Parent'); pos=get_param(p,'Position'); x=pos(1);
external=ismember(get_param(b,'BlockType'),{'Inport','InportShadow','Outport'});
label=replace(string(b(numel(scope)+2:end)),newline,' ')+":"+string(get_param(p,'PortType'))+string(get_param(p,'PortNumber'));
end
