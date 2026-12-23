function report = previewMoreLayout(system, opts)
%PREVIEWMORELAYOUT Run licensed MoRe Auto Layout on a private copy.
%   This is an explicit backend. It never changes the default SimuNanju
%   algorithm and never edits the source model. The returned report is shaped
%   for applyLayoutInPlace, so the normal semantic, line-tree and undo checks
%   remain in force.
arguments
    system
    opts.OutputDir (1,1) string = string(fullfile(tempdir,'SimuNanjuMoRePreviews'))
    opts.OpenPreview (1,1) logical = false
    opts.AllowMoReTradeoff (1,1) logical = false
    opts.MoReRoot (1,1) string = ""
end
scope = getfullname(get_param(system,'Handle')); root = bdroot(scope);
file = get_param(root,'FileName');
assert(strcmp(get_param(root,'SimulationStatus'),'stopped'),'simunanju:more:Running','请先停止仿真。');
assert(isfile(file) && strcmp(get_param(root,'Dirty'),'off'),'simunanju:more:Unsaved','MoRe 后端需要已保存且未修改的 SLX。');
sourceChecksum = Simulink.getFileChecksum(file);
[semantic,geometry,branches] = simunanju.layout.diagramSignature(scope);
base = simunanju.metrics.layoutMetrics(scope);
sourceTree = lineTreeSignature(scope); sourceScene = simunanju.layout.sceneModel(scope);
report = struct('source',file,'scope',scope,'release',version('-release'),'backend','MoRe', ...
    'accepted',false,'cancelled',false,'kind','full-model','mode','auto','selection',strings(0,1), ...
    'restricted',false,'eligibleBlocks',strings(0,1),'excludedBlocks',strings(0,1), ...
    'optimizeBlockHeights',false,'styleChanged',false,'routingOnly',false,'reason','', ...
    'strategy','MoRe Auto Layout','baseline',base,'metrics',base,'file','','previewScope','', ...
    'sourceChecksum',sourceChecksum,'previewChecksum','','backendGate','', ...
    'trials',struct('strategy',{},'accepted',{},'reason',{},'metrics',{},'seconds',{},'errorId',{}));
if ~isfolder(opts.OutputDir), [ok,msg]=mkdir(opts.OutputDir); assert(ok,'%s',msg); end
[ok,attr]=fileattrib(char(opts.OutputDir)); assert(ok,'simunanju:more:Output','%s',attr.Name);
runDir=tempname(attr.Name); [ok,msg]=mkdir(runDir); assert(ok,'simunanju:more:Output','%s',msg);
cleanup=onCleanup(@()cleanupRun(runDir));
[~,uid]=fileparts(tempname); uid=regexprep(uid,'[^A-Za-z0-9]','');
name=['snj_more_' uid(max(1,end-11):end)]; trialFile=fullfile(runDir,[name '.slx']);
assert(~bdIsLoaded(name) && isempty(which(name)),'simunanju:more:Collision','MoRe preview name collision.');
copyfile(file,trialFile); fileattrib(trialFile,'+w');
for d=dir(fullfile(fileparts(file),'*.sldd')).'
    copyfile(fullfile(d.folder,d.name),runDir);
end
t=tic; trial=struct('strategy','MoRe Auto Layout','accepted',false,'reason','','metrics',[], ...
    'seconds',NaN,'errorId','');
try
    ensureMoRePath(opts.MoReRoot);
    h=load_system(trialFile); owned=onCleanup(@()closeOwned(h)); %#ok<NASGU>
    trialScope=get_param(h,'Name'); open_system(trialScope); drawnow;
    mes.more.api.autoLayout(trialScope);
    save_system(h,'SaveDirtyReferencedModels','off');
    clear owned;
    h=load_system(trialFile); owned=onCleanup(@()closeOwned(h)); trialScope=get_param(h,'Name');
    [sem,geo,br]=simunanju.layout.diagramSignature(trialScope); %#ok<ASGLU>
    q=simunanju.metrics.layoutMetrics(trialScope); trial.metrics=q;
    tree=lineTreeSignature(trialScope); scene=simunanju.layout.sceneModel(trialScope);
    semanticOk=semanticCompatible(semantic,sem); branchOk=semanticOk; treeOk=lineTreeCompatible(sourceTree,tree);
    notesOk=isequaln(annotationPayload(sourceScene),annotationPayload(scene));
    hardOk=q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0 && q.numNonOrthogonalSegments==0;
    [gateOk,gateWhy]=simunanju.metrics.qualityGate(base,q,'auto');
    if ~opts.AllowMoReTradeoff && ~gateOk
        trial.reason=['MoRe 输出未通过相对输入质量门：' gateWhy];
    elseif ~semanticOk || ~branchOk || ~notesOk
        trial.reason=sprintf('MoRe 输出契约失败 semantic=%d annotations=%d',semanticOk,notesOk);
    elseif ~hardOk
        trial.reason='MoRe 输出仍有块重叠、穿块或斜线。';
    else
        trial.accepted=true; trial.reason='MoRe Auto Layout 通过语义、线树、注释、保存重开和质量门。';
    end
    trial.reason=[trial.reason sprintf(' [gate=%d hard=%d]',gateOk,hardOk)];
    report.backendGate=trial.reason;
    if trial.accepted
        save_system(h,trialFile,'SaveDirtyReferencedModels','off');
        clear owned; h=load_system(trialFile); owned=onCleanup(@()closeOwned(h)); trialScope=get_param(h,'Name');
        qReload=simunanju.metrics.layoutMetrics(trialScope);
        [semReload,~,brReload]=simunanju.layout.diagramSignature(trialScope);
        treeReload=lineTreeSignature(trialScope); sceneReload=simunanju.layout.sceneModel(trialScope);
        if ~isequaln(q,qReload) || ~isequaln(sem,semReload) || ...
                ~lineTreeCompatible(tree,treeReload) || ...
                ~isequaln(annotationPayload(scene),annotationPayload(sceneReload))
            trial.accepted=false; trial.reason='MoRe 输出保存重开后不一致。';
        end
    end
    if trial.accepted
        clear owned; finalFile=fullfile(attr.Name,[name '.slx']); movefile(trialFile,finalFile);
        report.accepted=true; report.file=finalFile; report.previewScope=[name scope(numel(root)+1:end)];
        report.writebackSupported=treeOk;
        report.metrics=trial.metrics; report.previewChecksum=Simulink.getFileChecksum(finalFile);
        if opts.OpenPreview, load_system(finalFile); open_system(report.previewScope,'window'); end
    end
catch ME
    where=''; for kk=1:min(3,numel(ME.stack)), where=[where sprintf(' [%s:%d]',ME.stack(kk).name,ME.stack(kk).line)]; end %#ok<AGROW>
    trial.reason=sprintf('MoRe 后端执行失败：%s%s',ME.message,where); trial.errorId=ME.identifier;
end
trial.seconds=toc(t); report.trials=trial; report.reason=trial.reason;
if strcmp(get_param(root,'Dirty'),'on') || ~strcmp(sourceChecksum,Simulink.getFileChecksum(file)) || ...
        ~isequaln(semantic,simunanju.layout.diagramSignature(scope))
    error('simunanju:more:SourceChanged','MoRe 后端期间源模型发生变化。');
end
end

function ensureMoRePath(moreRoot)
if isempty(which('mes.more.api.autoLayout'))
    if strlength(moreRoot)>0 && isfile(fullfile(moreRoot,'path_MoRe.m'))
        addpath(moreRoot,'-begin'); path_MoRe(true);
    else
        error('simunanju:more:Unavailable','MoRe API 不在 MATLAB 路径中。');
    end
else
    p=which('path_MoRe'); if ~isempty(p), path_MoRe(true); end
end
end

function out=lineTreeSignature(scope)
roots=get_param(scope,'Lines'); roots=reshape([roots.Handle],[],1); out=struct('root',{},'depth',{},'src',{},'dst',{},'points',{});
cache=containers.Map('KeyType','double','ValueType','char'); index=0;
for r=1:numel(roots)
    root=roots(r); src=endpointKey(get_param(root,'SrcPortHandle'),scope,cache); stack=root; depths=0;
    while ~isempty(stack)
        h=stack(1); stack(1)=[]; dep=depths(1); depths(1)=[]; index=index+1;
        d=get_param(h,'DstPortHandle'); dst=sort(arrayfun(@(p)endpointKey(p,scope,cache),d(:),'UniformOutput',false));
        out(index)=struct('root',r,'depth',dep,'src',src,'dst',{dst},'points',double(get_param(h,'Points'))); %#ok<AGROW>
        ch=get_param(h,'LineChildren'); ch=ch(ch>0); stack=[stack;ch(:)]; depths=[depths;repmat(dep+1,numel(ch),1)]; %#ok<AGROW>
    end
end
end
function k=endpointKey(port,scope,cache)
if isKey(cache,double(port)),k=cache(double(port));return;end
b=get_param(port,'Parent'); k=jsonencode({b(numel(scope)+2:end),get_param(port,'PortType'),get_param(port,'PortNumber')}); cache(double(port))=k;
end
function p=annotationPayload(scene)
p=struct('text',{},'position',{},'type',{});
for k=1:numel(scene.annotations), p(k)=struct('text',scene.annotations(k).text,'position',scene.annotations(k).position,'type',scene.annotations(k).type); end
end
function out=treeStructure(tree)
out=tree; if isempty(out),return;end
out=rmfield(out,'points');
end
function ok=lineTreeCompatible(a,b)
if isempty(a)||isempty(b), ok=isempty(a)&&isempty(b); return; end
aa=strings(numel(a),1); bb=strings(numel(b),1);
for k=1:numel(a), aa(k)=string(a(k).src)+"|"+strjoin(sort(string(a(k).dst)),";"); end
for k=1:numel(b), bb(k)=string(b(k).src)+"|"+strjoin(sort(string(b(k).dst)),";"); end
ok=isequal(sort(aa),sort(bb));
end
function ok=semanticCompatible(a,b)
ok=isequaln(a.blocks,b.blocks) && isequaln(a.inputs,b.inputs) && isequaln(a.outputs,b.outputs) && ...
    metadataClosureEqual(a.lineMetadata,b.lineMetadata) && isequaln(a.chartMetadata,b.chartMetadata);
end
function ok=metadataClosureEqual(a,b)
% MoRe may merge/split line metadata records while preserving the complete
% source-to-destination closure of every named signal.
ok=isequal(metadataClosure(a),metadataClosure(b));
end
function out=metadataClosure(v)
out=strings(0,1);
for k=1:numel(v)
    try
        x=jsondecode(v(k)); src=string(x{1}); name=string(x{3}); tag=string(x{4}); desc=string(x{5});
        out(end+1,1)=src+"|"+name+"|"+tag+"|"+desc; %#ok<AGROW>
    catch
        out(end+1,1)=string(v(k)); %#ok<AGROW>
    end
end
out=unique(sort(out));
end
function closeOwned(h), if ishandle(h), close_system(h,0); end, end
function cleanupRun(folder), if isfolder(folder), rmdir(folder,'s'); end, end
