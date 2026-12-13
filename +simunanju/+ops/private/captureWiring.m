function state=captureWiring(scope)
% Parent-layer state for structural edits. Do not equate a parent line's
% descendant list with a list of direct physical connections.
scope=char(scope); state.scope=scope;
b=sort(find_system(scope,'SearchDepth',1,'LookUnderMasks','all','FollowLinks','off', ...
    'IncludeCommented','on','Type','block','Parent',scope));
state.blocks=b(:); state.pos=zeros(numel(b),4);
for k=1:numel(b),state.pos(k,:)=get_param(b{k},'Position');end
roots=get_param(scope,'Lines'); nets=cell(numel(roots),1); ids=strings(numel(roots),1);
for k=1:numel(roots)
    line=roots(k).Handle; sp=get_param(line,'SrcPortHandle');
    assert(isscalar(sp) && sp>0 && strcmpi(get_param(sp,'PortType'),'outport'), ...
        'simunanju:structure:UnsupportedTree','Unconnected or unsupported signal source.');
    net.source=get_param(sp,'Parent'); net.port=get_param(sp,'PortNumber');
    ids(k)=string(jsonencode({net.source,net.port}));
    net.traces=trace(roots(k));
    net.portProps=readProps(sp,{'DataLogging','DataLoggingNameMode','DataLoggingName', ...
        'DataLoggingDecimateData','DataLoggingDecimation','DataLoggingSampleTime', ...
        'DataLoggingLimitDataPoints','DataLoggingMaxPoints','TestPoint','MustResolveToSignalObject','ShowPropagatedSignals'});
    nets{k}=net;
end
[state.ids,ix]=sort(ids); state.nets=nets(ix);
end

function branch=trace(item)
h=item.Handle; sinks=get_param(h,'DstPortHandle');
assert(~isempty(sinks) && all(sinks>0),'simunanju:structure:UnsupportedTree','Dangling branch.');
keys=strings(numel(sinks),1);
for j=1:numel(sinks)
    p=sinks(j);keys(j)=string(jsonencode({get_param(p,'Parent'),get_param(p,'PortType'),get_param(p,'PortNumber')}));
end
branch.key=string(jsonencode(cellstr(sort(keys))));
if isscalar(sinks)
    branch.dest=get_param(sinks,'Parent'); branch.kind=get_param(sinks,'PortType');
    branch.number=get_param(sinks,'PortNumber');
end
branch.points=get_param(h,'Points');
branch.props=readProps(h,{'Name','Tag','Description','FontName','FontSize','FontWeight','FontAngle'});
branch.children=cell(numel(item.Branch),1);
for j=1:numel(item.Branch),branch.children{j}=trace(item.Branch(j));end
% A replay can reverse Simulink's sibling enumeration without changing any
% real branch. Use terminals, not the array order, as the stable identity.
if numel(branch.children)>1
    [~,idx]=sort(cellfun(@(x)x.key,branch.children));
    branch.children=branch.children(idx);
end
end

function props=readProps(h,keys)
props=struct();
for k=1:numel(keys),props.(keys{k})=get_param(h,keys{k});end
end
