function report=removeSignalBackward(ctx,blocks,opts)
%REMOVESIGNALBACKWARD Remove a signal backward across subsystem boundaries.
% Follows the selected input upstream. When a line has sibling destinations,
% only the selected leaf is removed; otherwise subsystem Inport/Outport blocks
% carrying the signal are removed and the walk continues in the neighbour
% system. Normal blocks stop the walk. Undo restores ports, port order and
% line leaves from a graphical snapshot.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Port',[]);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
if ctx.DryRun, return; end
h=oneHandle(blocks); ph=get_param(h,'PortHandles');
if isempty(ph.Inport)
    error('simunanju:remove:NoInput','The selected block has no input port.');
end
p=choosePort(ph.Inport,opts.Port,'输入');
if get_param(ph.Inport(p),'Line')<=0
    error('simunanju:remove:NoSignal','The selected input has no signal.');
end
model=bdroot(getfullname(h));
destPath=string(getfullname(h));
destIdx=p;
% Special case: the selected path comes from a Bus Selector output. If that
% output has no sibling branch, remove the element from the selector.
line=get_param(ph.Inport(p),'Line'); root=lineRoot(line);
sp=get_param(root,'SrcPortHandle');
if isscalar(sp)&&sp>0
    srcBlock=string(get_param(sp,'Parent'));
    if strcmp(get_param(srcBlock,'BlockType'),'BusSelector')
        dests=captureDests(root);
        if numel(dests)<=1
            idx=find(get_param(srcBlock,'PortHandles').Outport==sp,1);
            if ~isempty(idx)
                signals=splitSignals(string(get_param(srcBlock,'OutputSignals')));
                origSignals=string(get_param(srcBlock,'OutputSignals'));
                snapshot=simunanju.ops.graphicalSnapshot(model);
                delete_line(root);
                keep=signals([1:idx-1 idx+1:numel(signals)]);
                set_param(char(srcBlock),'OutputSignals',char(strjoin(keep,",")));
                report=struct('source',srcBlock,'destination',destPath, ...
                    'partial',false,'removedPorts',strings(0,1), ...
                    'removedVirtual',strings(0,1), ...
                    'removedElements',signals(idx), ...
                    'boundaries',strings(0,1),'removedLines',1);
                try
                    ctx.push("向后删除总线元素", ...
                        @() undoBusElement(snapshot,srcBlock,origSignals), ...
                        @() redoBusElement(srcBlock,idx));
                catch ME
                    set_param(char(srcBlock),'OutputSignals',char(origSignals));
                    simunanju.ops.restoreGraphicalSnapshot(snapshot); rethrow(ME);
                end
                return
            end
        end
    end
end
snapshot=simunanju.ops.graphicalSnapshot(model);
report=doRemove(destPath,destIdx,model);
try
    ctx.push("向后删除信号", ...
        @() simunanju.ops.restoreGraphicalSnapshot(snapshot), ...
        @() doRemove(destPath,destIdx,model));
catch ME
    simunanju.ops.restoreGraphicalSnapshot(snapshot); rethrow(ME);
end
end

function report=doRemove(destPath,destIdx,model) %#ok<INUSD>
report=struct('source',"",'destination',destPath,'partial',false, ...
    'removedPorts',strings(0,1),'removedVirtual',strings(0,1), ...
    'boundaries',strings(0,1),'removedLines',0);
b=getSimulinkBlockHandle(char(destPath));
if b<=0, return; end
ph=get_param(b,'PortHandles');
if destIdx>numel(ph.Inport), return; end
visited=zeros(0,1); visitedVirtual=strings(0,1);
model=bdroot(getfullname(b));
removeUpstream(ph.Inport(destIdx));

    function removeUpstream(port)
        l=get_param(port,'Line');
        if l<=0, return; end
        root=lineRoot(l);
        if any(visited==root), return; end
        visited(end+1,1)=root;
        dests=captureDests(root);
        if numel(dests)>1
            try
                delete_line(l);
            catch
            end
            report.partial=true;
            report.removedLines=report.removedLines+1;
            return
        end
        sp=get_param(root,'SrcPortHandle');
        if ~isscalar(sp)||sp<=0
            try
                delete_line(root);
            catch
            end
            return
        end
        srcBlock=string(get_param(sp,'Parent'));
        srcIdx=find(get_param(srcBlock,'PortHandles').Outport==sp,1);
        try
            delete_line(root);
        catch
        end
        report.removedLines=report.removedLines+1;
        if isempty(srcIdx), return; end
        report.source=srcBlock;
        bt=get_param(srcBlock,'BlockType');
        switch bt
            case 'Inport'
                parentSys=string(get_param(srcBlock,'Parent'));
                if strcmp(get_param(parentSys,'Type'),'block_diagram')
                    report.boundaries(end+1,1)="顶层输入端口: "+srcBlock;
                    return
                end
                pnum=str2double(get_param(srcBlock,'Port'));
                sph=get_param(char(parentSys),'PortHandles');
                if pnum<1||pnum>numel(sph.Inport)
                    report.boundaries(end+1,1)="找不到上级输入端口: "+srcBlock;
                    return
                end
                parentPort=sph.Inport(pnum);
                removeUpstream(parentPort);
                try
                    delete_block(char(srcBlock));
                catch
                end
                report.removedPorts(end+1,1)=srcBlock;
            case 'SubSystem'
                if isBoundarySubsystem(srcBlock)
                    report.boundaries(end+1,1)="库/变体子系统: "+srcBlock;
                    return
                end
                outs=find_system(char(srcBlock),'SearchDepth',1,'Type','Block','BlockType','Outport');
                if ischar(outs), outs={outs}; end
                outPath="";
                for k=1:numel(outs)
                    if str2double(get_param(outs{k},'Port'))==srcIdx
                        outPath=string(outs{k}); break;
                    end
                end
                if strlength(outPath)==0
                    report.boundaries(end+1,1)="找不到内部输出端口: "+srcBlock;
                    return
                end
                oph=get_param(char(outPath),'PortHandles');
                removeUpstream(oph.Inport(1));
                try
                    delete_block(char(outPath));
                catch
                end
                report.removedPorts(end+1,1)=outPath;
            case 'Goto'
                report.boundaries(end+1,1)="Goto: "+srcBlock;
            case 'From'
                removeFromAndGoto(srcBlock);
            case {'BusCreator','BusSelector'}
                report.boundaries(end+1,1)=string(bt)+": "+srcBlock;
            case 'ModelReference'
                report.boundaries(end+1,1)="模型引用: "+srcBlock;
            otherwise
                % Normal source: the selected path ends here.
        end
    end

    function removeFromAndGoto(fpath)
        if any(visitedVirtual==fpath), return; end
        visitedVirtual(end+1,1)=fpath;
        tag=string(get_param(char(fpath),'GotoTag'));
        gotos=find_system(model,'Type','Block','BlockType','Goto');
        if ischar(gotos), gotos={gotos}; end
        fromSys=string(get_param(char(fpath),'Parent'));
        cand=strings(0,1);
        for q=1:numel(gotos)
            gp=string(gotos{q});
            if string(get_param(char(gp),'GotoTag'))~=tag, continue; end
            gSys=string(get_param(char(gp),'Parent'));
            try
                vis=lower(string(get_param(char(gp),'TagVisibility')));
            catch
                vis="local";
            end
            switch vis
                case "local"
                    ok=fromSys==gSys;
                case "scoped"
                    ok=fromSys==gSys||startsWith(fromSys,gSys+"/");
                otherwise
                    ok=true;
            end
            if ok, cand(end+1,1)=gp; end %#ok<AGROW>
        end
        if numel(cand)~=1
            report.boundaries(end+1,1)="From 标签作用域不唯一: "+fpath;
            return
        end
        gp=cand(1); gh=getSimulinkBlockHandle(char(gp));
        if gh>0
            inp=get_param(gh,'PortHandles').Inport;
            if ~isempty(inp), removeUpstream(inp(1)); end
            try
                delete_block(char(gp));
            catch
            end
            report.removedVirtual(end+1,1)=gp;
        end
        try
            delete_block(char(fpath));
        catch
        end
        report.removedVirtual(end+1,1)=fpath;
    end

    function dests=captureDests(root)
        dests=struct('path',{},'idx',{});
        for sg=segmentsOf(root)'
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                db=get_param(dp,'Parent');
                idx=find(get_param(db,'PortHandles').Inport==dp,1);
                if isempty(idx), continue; end
                if ~isempty(dests)&&any([dests.path]==string(db)&[dests.idx]==idx), continue; end
                dests(end+1)=struct('path',string(db),'idx',idx); %#ok<AGROW>
            end
        end
    end
end

function tf=isBoundarySubsystem(h)
tf=false;
try
    ls=string(get_param(h,'LinkStatus'));
catch
    ls="none";
end
if strlength(ls)>0&&ls~="none", tf=true; return; end
try
    vc=string(get_param(h,'VariantControl'));
    if strlength(vc)>0, tf=true; end
catch
end
end

function p=choosePort(ports,requested,label)
if ~isempty(requested)
    p=double(requested);
    if p>=1&&p<=numel(ports), return; end
end
open=false(1,numel(ports));
for k=1:numel(ports), open(k)=get_param(ports(k),'Line')<=0; end
if sum(open)==1, p=find(open,1); return; end
if numel(ports)==1, p=1; return; end
answer=inputdlg({sprintf('选择%s端口（1..%d）：',label,numel(ports))}, ...
    '删除信号',[1 40],{'1'});
if isempty(answer), p=1; else, p=str2double(answer{1}); end
end

function h=oneHandle(blocks)
if isempty(blocks), error('simunanju:remove:NoSelection','Select a block.'); end
if iscell(blocks), b=blocks{1}; else, b=blocks(1); end
if isnumeric(b), h=double(b); else, h=get_param(char(b),'Handle'); end
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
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

function undoBusElement(snapshot,selector,origSignals)
set_param(char(selector),'OutputSignals',char(origSignals));
simunanju.ops.restoreGraphicalSnapshot(snapshot);
end

function redoBusElement(selector,idx)
h=getSimulinkBlockHandle(char(selector));
if h<=0, return; end
signals=splitSignals(string(get_param(h,'OutputSignals')));
l=get_param(get_param(h,'PortHandles').Outport(idx),'Line');
if l>0, delete_line(lineRoot(l)); end
keep=signals([1:idx-1 idx+1:numel(signals)]);
set_param(h,'OutputSignals',char(strjoin(keep,",")));
end

function signals=splitSignals(text)
parts=strtrim(split(text,","));
signals=parts(strlength(parts)>0);
end

function dests=captureDests(root)
dests=struct('path',{},'idx',{});
for sg=segmentsOf(root)'
    dps=get_param(sg,'DstPortHandle');
    for dp=reshape(dps,1,[])
        if dp<=0, continue; end
        db=get_param(dp,'Parent');
        idx=find(get_param(db,'PortHandles').Inport==dp,1);
        if isempty(idx), continue; end
        if ~isempty(dests)&&any([dests.path]==string(db)&[dests.idx]==idx), continue; end
        dests(end+1)=struct('path',string(db),'idx',idx); %#ok<AGROW>
    end
end
end
