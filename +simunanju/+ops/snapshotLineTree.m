function state=snapshotLineTree(root)
%SNAPSHOTLINETREE Record a line tree's source, destinations and geometry.
srcPort=get_param(root,'SrcPortHandle');
if ~isscalar(srcPort)||srcPort<=0
    error('simunanju:lineTree:NoSource','The line tree has no source port.');
end
srcPath=string(get_param(srcPort,'Parent'));
srcIdx=find(get_param(srcPath,'PortHandles').Outport==srcPort,1);
if isempty(srcIdx), error('simunanju:lineTree:NoSource','Cannot resolve the source port index.'); end
dests=struct('path',{},'idx',{},'pts',{},'name',{});
segs=segmentsOf(root);
for sg=segs'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp<=0, continue; end
        db=get_param(dp,'Parent');
        idx=find(get_param(db,'PortHandles').Inport==dp,1);
        if isempty(idx), continue; end
        if ~isempty(dests)&&any([dests.path]==string(db)&[dests.idx]==idx), continue; end
        dests(end+1)=struct('path',string(db),'idx',idx, ...
            'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
    end
end
state=struct('root',root,'srcPath',srcPath,'srcIdx',srcIdx, ...
    'dests',dests,'segments',numel(segs));
end

function segs=segmentsOf(root)
segs=root; todo=root;
while ~isempty(todo)
    s=todo(1); todo(1)=[];
    ch=get_param(s,'LineChildren'); ch=ch(ch>0);
    segs=[segs;ch(:)];
    todo=[todo;ch(:)];
end
segs=unique(segs,'stable');
end
