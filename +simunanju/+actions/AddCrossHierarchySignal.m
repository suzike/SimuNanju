classdef AddCrossHierarchySignal < simunanju.actions.Action
%ADDCROSSHIERARCHYSIGNAL Connect a source port to a destination input across subsystems.
    methods
        function s=metadata(~)
            s=struct('id','addCrossHierarchySignal', ...
                'labelEN','Add Cross-Hierarchy Signal', ...
                'labelZH','跨层添加信号','category','signalRouting', ...
                'description','把源块输出连到目的块输入，自动补齐沿途子系统 Inport/Outport 与连线；可撤销');
        end
        function tf=isEnabled(~,ctx), tf=strlength(ctx.SystemPath)>0&&ctx.hasSelection(); end
        function run(~,ctx)
            sel=ctx.selectedHandles();
            if isempty(sel)
                error('simunanju:hierarchy:Selection','Select a source block.');
            end
            src=sel(1);
            srcPh=get_param(src,'PortHandles');
            if isempty(srcPh.Outport)
                error('simunanju:hierarchy:NoOutput','The source block has no output port.');
            end
            dst=0;
            if numel(sel)>=2, dst=sel(2); end
            dstPath=""; if dst>0, dstPath=string(getfullname(dst)); end
            srcPort=firstOpenPort(srcPh.Outport);
            dstPort=1;
            if dst>0
                dph=get_param(dst,'PortHandles');
                if ~isempty(dph.Inport), dstPort=firstFreePort(dph.Inport); end
            end
            base=signalBase(src,srcPh.Outport(1));
            if isfield(ctx.Options,'Destination')
                dstPath=string(ctx.Options.Destination);
                if isfield(ctx.Options,'SourcePort'),srcPort=ctx.Options.SourcePort;end
                if isfield(ctx.Options,'DestinationPort'),dstPort=ctx.Options.DestinationPort;end
                if isfield(ctx.Options,'Name'),base=string(ctx.Options.Name);end
            else
                answer=inputdlg({'源输出端口号：','目标块路径：','目标输入端口号：','新端口名称：'}, ...
                    '跨层添加信号',[1 70;1 70;1 70;1 70], ...
                    {num2str(srcPort),char(dstPath),num2str(dstPort),char(base)});
                if isempty(answer), return; end
                srcPort=str2double(answer{1}); dstPath=strtrim(string(answer{2}));
                dstPort=str2double(answer{3}); base=strtrim(string(answer{4}));
            end
            if ~isscalar(srcPort)||srcPort~=fix(srcPort)||srcPort<1||srcPort>numel(srcPh.Outport)
                error('simunanju:hierarchy:Port','Invalid source output port.');
            end
            if strlength(dstPath)==0||getSimulinkBlockHandle(char(dstPath))<=0
                error('simunanju:hierarchy:Target','Target block does not exist.');
            end
            dph=get_param(getSimulinkBlockHandle(char(dstPath)),'PortHandles');
            if ~isscalar(dstPort)||dstPort~=fix(dstPort)||dstPort<1||dstPort>numel(dph.Inport)
                error('simunanju:hierarchy:Port','Invalid target input port.');
            end
            if get_param(dph.Inport(dstPort),'Line')>0
                error('simunanju:hierarchy:Occupied','The target input port is already connected.');
            end
            if strlength(base)==0, base=signalBase(src,srcPh.Outport(srcPort)); end
            result=simunanju.ops.connectAcrossHierarchy(src,srcPort,dstPath,dstPort, ...
                struct('PortName',base));
            box=simunanju.ops.StateBox(result);
            try
                ctx.push("跨层添加信号", ...
                    @() simunanju.ops.removeCreatedPath(box.Value), ...
                    @() redoConnect(box,src,srcPort,dstPath,dstPort,base));
            catch ME
                simunanju.ops.removeCreatedPath(result); rethrow(ME);
            end
            fprintf('跨层添加信号：创建 %d 个端口块、%d 条线\n', ...
                numel(result.blocks),numel(result.lines));
        end
    end
end

function p=firstOpenPort(ports)
p=1;
for k=1:numel(ports)
    if get_param(ports(k),'Line')<=0, p=k; return; end
end
end

function p=firstFreePort(ports)
p=1;
for k=1:numel(ports)
    if get_param(ports(k),'Line')<=0, p=k; return; end
end
end

function base=signalBase(block,port)
l=get_param(port,'Line');
if l>0
    r=l; q=get_param(r,'LineParent');
    while q>0, r=q; q=get_param(r,'LineParent'); end
    nm=string(get_param(r,'Name'));
    if strlength(nm)>0, base=nm; return; end
end
base=string(get_param(block,'Name'));
end

function redoConnect(box,src,srcPort,dstPath,dstPort,base)
box.Value=simunanju.ops.connectAcrossHierarchy(src,srcPort,dstPath,dstPort,struct('PortName',base));
end
