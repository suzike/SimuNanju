function report=moveInterface(ctx,sysBlock,opts)
%MOVEINTERFACE Renumber ordinary ports without disconnecting any signal.
% R2023b moves the existing external pin with its corresponding port block.
% Reconnecting the lines would destroy shared branches and their metadata.
arguments
    ctx
    sysBlock
    opts (1,1) struct = struct()
end
if ~isfield(opts,'Direction'),opts.Direction="in";end
if ~isfield(opts,'Order'),opts.Order=[];end
direction=string(opts.Direction);
assert(isscalar(direction) && ismember(direction,["in","out"]),'simunanju:interface:Direction','Direction must be in or out.');
h=get_param(sysBlock,'Handle');
assert(isscalar(h) && strcmp(get_param(h,'BlockType'),'SubSystem'), ...
    'simunanju:interface:NotSubsystem','Select a subsystem block.');
s=getfullname(h); type='Inport'; if direction=="out",type='Outport';end
assert(strcmp(get_param(h,'StaticLinkStatus'),'none') && strcmp(get_param(h,'Mask'),'off') && ...
    strcmpi(get_param(h,'SFBlockType'),'NONE') && strcmp(get_param(h,'Permissions'),'ReadWrite') && ...
    isempty(get_param(h,'ReferencedSubsystem')) && strcmp(get_param(h,'Variant'),'off'), ...
    'simunanju:interface:Protected','Only ordinary writable subsystems can be reordered.');
blocks=find_system(s,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','block','BlockType',type);
n=numel(blocks); assert(n>=2,'simunanju:interface:TooFew','The subsystem has fewer than two %s ports.',type);
[nums,idx]=sort(str2double(get_param(blocks,'Port'))); blocks=blocks(idx);
pins=get_param(h,'PortHandles'); pins=pins.(type); pins=pins(:);
assert(isequal(nums(:),(1:n).') && numel(pins)==n && all(strcmp(get_param(blocks,'IsBusElementPort'),'off')), ...
    'simunanju:interface:Unsupported','Only one ordinary port block per external pin is supported.');
names=string(get_param(blocks,'Name')); requested=opts.Order;
if isempty(requested)
    answer=inputdlg({sprintf('按目标顺序输入端口序号（1..%d，逗号分隔）：',n)}, ...
        '移动接口端口',[1 60],{char(strjoin(string(1:n),','))});
    if isempty(answer),report=[];return;end
    requested=str2double(split(string(answer{1}),','));
end
if isstring(requested) || iscellstr(requested)
    [~,order]=ismember(string(requested(:)),names);
else
    order=double(requested(:));
end
original=(1:n).';
assert(isequal(sort(order),original),'simunanju:interface:Order','The requested order is not a permutation of the ports.');
report=struct('subsystem',string(s),'direction',direction,'oldOrder',names, ...
    'newOrder',names(order),'dryRun',ctx.DryRun);
if ctx.DryRun || isequal(order,original),return;end
apply(h,type,blocks,pins,original,order);
try
    ctx.push('移动接口端口',@()apply(h,type,blocks,pins,order,original), ...
        @()apply(h,type,blocks,pins,original,order));
catch err
    apply(h,type,blocks,pins,order,original);rethrow(err);
end
end

function apply(h,type,blocks,pins,from,to)
requireOrder(h,type,blocks,pins,from);
try
    renumber(blocks,to); requireOrder(h,type,blocks,pins,to);
catch err
    renumber(blocks,from); requireOrder(h,type,blocks,pins,from);rethrow(err);
end
end
function requireOrder(h,type,blocks,pins,order)
ph=get_param(h,'PortHandles'); actual=ph.(type);
assert(isequal(actual(:),pins(order)) && isequal(str2double(get_param(blocks(order),'Port')),(1:numel(order)).'), ...
    'simunanju:interface:Conflict','Interface pins or port order do not match the expected state.');
end
function renumber(blocks,order)
% Port is an insertion operation: fill low positions first.
for k=1:numel(order)
    b=blocks(order(k));
    if str2double(get_param(b,'Port'))~=k,set_param(b,'Port',num2str(k));end
end
end
