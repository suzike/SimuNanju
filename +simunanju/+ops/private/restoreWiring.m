function restoreWiring(state)
% Restore a structural edit's saved parent layer. Retain unaffected trees;
% rebuild only nets whose physical branch partition or endpoints changed.
sys=state.scope;
for k=1:numel(state.blocks)
    b=state.blocks{k};
    if ~isequal(get_param(b,'Position'),state.pos(k,:)),set_param(b,'Position',state.pos(k,:));end
end
cur=captureWiring(sys);
assert(isequal(cur.blocks,state.blocks),'simunanju:structure:Conflict','Unexpected blocks in %s.',sys);
[exists,index]=ismember(state.ids,cur.ids); replace=~exists;
for k=reshape(find(exists),1,[])
    replace(k)=~sameTree(cur.nets{index(k)}.traces,state.nets{k}.traces);
end
remove=~ismember(cur.ids,state.ids(~replace));
for k=reshape(find(remove),1,[])
    delete_line(get_param(sourcePin(cur.nets{k}),'Line'));
end
for k=reshape(find(replace),1,[])
    net=state.nets{k}; p=sourcePin(net);
    if isempty(net.traces.children)
        add_line(sys,p,sinkPin(net.traces),'autorouting','off');
    else
        % Points are the original editor tips, not pin coordinates. Adding
        % trunks first preserves the exact tap used by each descendant.
        draw(sys,net.traces);
    end
end
for k=1:numel(state.nets)
    net=state.nets{k}; p=sourcePin(net); l=get_param(p,'Line');
    assert(l>0,'simunanju:structure:Line','Missing output line: %s/%d.',net.source,net.port);
    replay(l,net.traces); put(p,net.portProps);
end
check=captureWiring(sys);
assert(isequal(state.ids,check.ids),'simunanju:structure:Readback','Connected sources differ after replay.');
bad=find(any(state.pos~=check.pos,2),1);
if ~isempty(bad)
    error('simunanju:structure:Readback','%s expected %s, got %s.',state.blocks{bad}, ...
        mat2str(state.pos(bad,:)),mat2str(check.pos(bad,:)));
end
for k=1:numel(state.nets)
    a=state.nets{k}; b=check.nets{k};
    assert(isequaln(a.portProps,b.portProps) && sameTree(a.traces,b.traces,true), ...
        'simunanju:structure:Readback','Signal or branch metadata differs at %s/%d.',a.source,a.port);
end
end

function tf=sameTree(a,b,full)
if nargin<3,full=false;end
tf=a.key==b.key && numel(a.children)==numel(b.children);
if ~tf,return;end
if full && (~isequaln(a.props,b.props) || ~isequaln(a.points,b.points)),tf=false;return;end
for k=1:numel(a.children)
    j=find(cellfun(@(x)x.key==a.children{k}.key,b.children),1);
    if isempty(j) || ~sameTree(a.children{k},b.children{j},full),tf=false;return;end
end
end

function p=sourcePin(net)
ph=get_param(net.source,'PortHandles'); p=ph.Outport(net.port);
end
function p=sinkPin(t)
ph=get_param(t.dest,'PortHandles'); kinds=fieldnames(ph);
field=kinds{strcmpi(kinds,t.kind)}; p=ph.(field)(t.number);
end
function draw(sys,trace)
add_line(sys,trace.points);
for j=1:numel(trace.children),draw(sys,trace.children{j});end
end
function replay(line,trace)
if ~isequal(get_param(line,'Points'),trace.points),set_param(line,'Points',trace.points);end
put(line,trace.props);
kids=get_param(line,'LineChildren');kids=kids(kids>0);
assert(numel(kids)==numel(trace.children),'simunanju:structure:Tree','Branch count differs after recreation.');
for k=1:numel(kids)
    d=get_param(kids(k),'DstPortHandle'); keys=strings(numel(d),1);
    for j=1:numel(d)
        keys(j)=string(jsonencode({get_param(d(j),'Parent'),get_param(d(j),'PortType'),get_param(d(j),'PortNumber')}));
    end
    key=string(jsonencode(cellstr(sort(keys))));
    ix=find(cellfun(@(b)b.key==key,trace.children));
    assert(isscalar(ix),'simunanju:structure:Tree','Cannot pair a recreated branch with its original sinks.');
    replay(kids(k),trace.children{ix});
end
end
function put(h,props)
for key=fieldnames(props).'
    k=key{1}; v=props.(k);
    if ~isequaln(get_param(h,k),v),set_param(h,k,v);end
end
end
