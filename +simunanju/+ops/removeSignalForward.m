function report=removeSignalForward(ctx,blocks,opts)
%REMOVESIGNALFORWARD Remove a signal tree forward across subsystem boundaries.
% Lines are removed up to non-virtual blocks; subsystem Inport/Outport blocks
% that carry the signal are removed and the walk continues in the neighbouring
% system. Normal blocks, Goto/From, bus blocks and model references stop the
% walk and are reported. Undo restores all ports, port order and line leaves
% from a graphical snapshot.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Port',[],'Element',[]);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
if ctx.DryRun, return; end
h=oneHandle(blocks); ph=get_param(h,'PortHandles');
if isempty(ph.Outport)
    error('simunanju:remove:NoOutput','The selected block has no output port.');
end
model=bdroot(getfullname(h));
sourcePath=string(getfullname(h));
if strcmp(get_param(h,'BlockType'),'BusSelector')
    signals=splitSignals(string(get_param(h,'OutputSignals')));
    idx=double(opts.Element);
    if isempty(idx)||idx<1||idx>numel(signals)
        error('simunanju:remove:Element','Choose a Bus Selector output element.');
    end
    if get_param(ph.Outport(idx),'Line')<=0
        error('simunanju:remove:NoSignal','The selected bus element has no signal.');
    end
    origSignals=string(get_param(h,'OutputSignals'));
    snapshot=simunanju.ops.graphicalSnapshot(model);
    report=doRemove(sourcePath,idx);
    report.removedElements=signals(idx);
    keep=signals([1:idx-1 idx+1:numel(signals)]);
    set_param(h,'OutputSignals',char(strjoin(keep,",")));
    try
        ctx.push("向前删除总线元素", ...
            @() undoBusElement(snapshot,h,origSignals), ...
            @() redoBusElement(sourcePath,idx));
    catch ME
        set_param(h,'OutputSignals',char(origSignals));
        simunanju.ops.restoreGraphicalSnapshot(snapshot); rethrow(ME);
    end
    return
end
p=choosePort(ph.Outport,opts.Port,'输出');
l=get_param(ph.Outport(p),'Line');
if l<=0, error('simunanju:remove:NoSignal','The selected output has no signal.'); end
snapshot=simunanju.ops.graphicalSnapshot(model);
sourceIdx=p;
report=doRemove(sourcePath,sourceIdx);
try
    ctx.push("向前删除信号", ...
        @() simunanju.ops.restoreGraphicalSnapshot(snapshot), ...
        @() doRemove(sourcePath,sourceIdx));
catch ME
    simunanju.ops.restoreGraphicalSnapshot(snapshot); rethrow(ME);
end
end

function undoBusElement(snapshot,selector,origSignals)
set_param(selector,'OutputSignals',char(origSignals));
simunanju.ops.restoreGraphicalSnapshot(snapshot);
end

function redoBusElement(sourcePath,idx)
h=getSimulinkBlockHandle(char(sourcePath));
if h<=0, return; end
signals=splitSignals(string(get_param(h,'OutputSignals')));
doRemove(sourcePath,idx);
keep=signals([1:idx-1 idx+1:numel(signals)]);
set_param(h,'OutputSignals',char(strjoin(keep,",")));
end

function report=doRemove(sourcePath,sourceIdx)
report=struct('source',sourcePath,'destinations',strings(0,1), ...
    'removedPorts',strings(0,1),'removedVirtual',strings(0,1), ...
    'removedElements',strings(0,1),'boundaries',strings(0,1), ...
    'removedLines',0,'dryRun',false);
h=getSimulinkBlockHandle(char(sourcePath));
if h<=0, return; end
model=bdroot(getfullname(h));
ph=get_param(h,'PortHandles');
if sourceIdx>numel(ph.Outport), return; end
l=get_param(ph.Outport(sourceIdx),'Line');
if l<=0, return; end
visited=zeros(0,1); visitedVirtual=strings(0,1);
deleteNet(lineRoot(l));

    function deleteNet(root)
        if root<=0||any(visited==root), return; end
        visited(end+1,1)=root;
        dests=captureDests(root);
        try
            delete_line(root);
        catch
            return
        end
        report.removedLines=report.removedLines+1;
        for q=1:numel(dests)
            handleDest(dests(q).path,dests(q).idx);
        end
    end

    function removeGotoAndFroms(gpath)
        if any(visitedVirtual==gpath), return; end
        visitedVirtual(end+1,1)=gpath;
        tag=string(get_param(char(gpath),'GotoTag'));
        try
            vis=lower(string(get_param(char(gpath),'TagVisibility')));
        catch
            vis="local";
        end
        gotoSys=string(get_param(char(gpath),'Parent'));
        froms=find_system(model,'Type','Block','BlockType','From');
        if ischar(froms), froms={froms}; end
        for q=1:numel(froms)
            fp=string(froms{q});
            if string(get_param(char(fp),'GotoTag'))~=tag, continue; end
            fromSys=string(get_param(char(fp),'Parent'));
            switch vis
                case "local"
                    ok=fromSys==gotoSys;
                case "scoped"
                    ok=fromSys==gotoSys||startsWith(fromSys,gotoSys+"/");
                otherwise
                    ok=true;
            end
            if ~ok, continue; end
            fh=getSimulinkBlockHandle(char(fp));
            if fh<=0, continue; end
            outp=get_param(fh,'PortHandles').Outport;
            if ~isempty(outp)
                l=get_param(outp(1),'Line');
                if l>0, deleteNet(lineRoot(l)); end
            end
            try
                delete_block(char(fp));
            catch
            end
            report.removedVirtual(end+1,1)=fp;
        end
        if getSimulinkBlockHandle(char(gpath))>0
            try
                delete_block(char(gpath));
            catch
            end
            report.removedVirtual(end+1,1)=gpath;
        end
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

    function handleDest(path,idx)
        b=getSimulinkBlockHandle(char(path));
        if b<=0, return; end
        bt=get_param(b,'BlockType');
        switch bt
            case 'Outport'
                parent=string(get_param(b,'Parent'));
                if strcmp(get_param(parent,'Type'),'block_diagram')
                    report.destinations(end+1,1)=path;
                    return
                end
                pnum=str2double(get_param(b,'Port'));
                ph2=get_param(parent,'PortHandles');
                if pnum>=1&&pnum<=numel(ph2.Outport)
                    l=get_param(ph2.Outport(pnum),'Line');
                    if l>0, deleteNet(lineRoot(l)); end
                end
                try
                    delete_block(char(path));
                catch
                end
                report.removedPorts(end+1,1)=path;
            case 'SubSystem'
                if isBoundarySubsystem(b)
                    report.boundaries(end+1,1)="库/变体子系统: "+path;
                    return
                end
                ins=find_system(char(path),'SearchDepth',1,'Type','Block','BlockType','Inport');
                if ischar(ins), ins={ins}; end
                inPath="";
                for k=1:numel(ins)
                    if str2double(get_param(ins{k},'Port'))==idx
                        inPath=string(ins{k}); break;
                    end
                end
                if strlength(inPath)==0
                    report.boundaries(end+1,1)="找不到输入端口: "+path;
                    return
                end
                iph=get_param(char(inPath),'PortHandles');
                l=get_param(iph.Outport(1),'Line');
                if l>0, deleteNet(lineRoot(l)); end
                try
                    delete_block(char(inPath));
                catch
                end
                report.removedPorts(end+1,1)=inPath;
            case 'Goto'
                removeGotoAndFroms(path);
            case 'From'
                report.boundaries(end+1,1)="From: "+path;
            case {'BusCreator','BusSelector'}
                report.boundaries(end+1,1)=string(bt)+": "+path;
            case 'ModelReference'
                report.boundaries(end+1,1)="模型引用: "+path;
            otherwise
                report.destinations(end+1,1)=path;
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

function signals=splitSignals(text)
parts=strtrim(split(text,","));
signals=parts(strlength(parts)>0);
end
