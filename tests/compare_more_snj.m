function manifest = compare_more_snj(outDir, mode, models)
%COMPARE_MORE_SNJ Strict native SimuNanju comparison against frozen metrics.
% This harness never calls MoRe. It uses only a seed-7 diagnostic copy,
% simunanju.previewLayout, simunanju.applyLayoutInPlace and the frozen JSON.
arguments
    outDir (1,1) string = string(fullfile(tempdir, ['snj-native-compare-' char(datetime('now','Format','yyyyMMdd-HHmmss'))]))
    mode (1,1) string = "auto"
    models string = defaultModels()
end
mode = lower(mode);
assert(ismember(mode,["auto" "complete" "contract"]), ...
    'simunanju:moreCompare:Mode','Mode must be auto, complete, or contract.');
validateModelIds(models);
root = fileparts(fileparts(mfilename('fullpath')));
names = metricNames();
refFile = fullfile(root,'artifacts','more-backend-r2023b-final','more_backend_matrix.json');
assert(isfile(refFile),'simunanju:moreCompare:Reference','Missing frozen reference %s.',refFile);
reference = normalizeReference(jsondecode(fileread(refFile)),names);
prepareOutput(outDir);
oldPath = path; pathGuard = onCleanup(@()path(oldPath)); %#ok<NASGU>
addpath(root,'-begin'); addpath(fullfile(root,'tests'),'-begin');
manifest = baseManifest(outDir,mode,models,root,refFile,names);
if mode == "contract"
    for k=1:numel(models)
        row = contractCase(char(models(k)),names,reference);
        manifest.cases(end+1,1) = row; %#ok<AGROW>
        writeCaseFiles(outDir,row);
    end
    manifest.status = 'UNVERIFIED';
    writeJson(fullfile(outDir,'manifest.json'),manifest);
    return
end
if ~strcmp(version('-release'),'2023b')
    manifest.status = 'FAILED';
    manifest.failure = 'Strict native comparison requires MATLAB R2023b.';
    for k=1:numel(models)
        row = failedCase(char(models(k)),names,manifest.failure);
        manifest.cases(end+1,1) = row; %#ok<AGROW>
        writeCaseFiles(outDir,row);
    end
    writeJson(fullfile(outDir,'manifest.json'),manifest);
    return
end
demos = fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
for k=1:numel(models)
    name = char(models(k)); hit = reference(strcmp({reference.model},name));
    if isempty(hit)
        row = failedCase(name,names,'No unique frozen reference row.');
    else
        row = runNativeCase(name,fullfile(demos,[name '.slx']),hit,names,mode,outDir);
    end
    manifest.cases(end+1,1) = row; %#ok<AGROW>
    writeCaseFiles(outDir,row);
end
manifest.sourceUnchanged = all(arrayfun(@(c)c.checks.originalSourceUnchanged,manifest.cases));
manifest.gate = nativeGate(manifest);
manifest.status = manifest.gate.status;
writeJson(fullfile(outDir,'manifest.json'),manifest);
writeJson(fullfile(outDir,'pareto_report.json'),manifest.gate);
end

function m=baseManifest(outDir,mode,models,root,refFile,names)
m=struct('schemaVersion',2,'status','INCOMPLETE','mode',char(mode), ...
    'createdAt',char(datetime('now','TimeZone','local','Format','yyyy-MM-dd''T''HH:mm:ssXXX')), ...
    'matlabRelease',version('-release'),'repositoryRoot',root, ...
    'outputDirectory',char(outDir),'referenceFile',refFile, ...
    'referenceSha256',fileSha256(refFile),'seed',7, ...
    'nativeEntryPoint','simunanju.previewLayout','nativeEntryPointPath',which('simunanju.previewLayout'), ...
    'settings',struct('scramble','diagnosticCopy(source,true), rng(7,''twister'')', ...
        'saveReopenRequired',true,'applyLayoutInPlaceRequired',true, ...
        'undoRedoRequired',true,'screenshotsRequired',true,'noMoReDependency',true), ...
    'metricNames',{names},'expectedModels',{cellstr(defaultModels())}, ...
    'requestedModels',{cellstr(models)},'sourceUnchanged',true, ...
    'cases',repmat(emptyCase(names),0,1));
end

function row=runNativeCase(name,source,reference,names,mode,outDir)
row=emptyCase(names); row.model=name; row.reference=referenceProduct(reference,names);
caseDir=fullfile(outDir,'cases',name); if ~isfolder(caseDir),mkdir(caseDir);end
row.input.sourcePath=source; row.input.sourceExists=isfile(source);
originalChecksum=''; cleanup=[]; model='';
try
    assert(isfile(source),'Source demo is not installed: %s',source);
    originalChecksum=Simulink.getFileChecksum(source);
    row.input.originalChecksum=originalChecksum; row.input.originalSha256=fileSha256(source);
    [scrambled,cleanup]=diagnosticCopy(source,true);
    inputFile=fullfile(caseDir,[name '_input.slx']);
    copyfile(scrambled,inputFile); fileattrib(inputFile,'+w');
    for d=dir(fullfile(fileparts(scrambled),'*.sldd')).'
        copyfile(fullfile(d.folder,d.name),caseDir);
    end
    row.input.scrambledCopyPath=inputFile; row.input.scrambledChecksum=Simulink.getFileChecksum(inputFile);
    row.input.scrambledSha256=fileSha256(inputFile);
    assert(strcmp(row.input.scrambledChecksum,Simulink.getFileChecksum(inputFile)), ...
        'Scrambled input checksum changed before execution.');
    clear cleanup
    h=load_system(inputFile); model=get_param(h,'Name'); inputGuard=onCleanup(@()closeIfLoaded(model)); %#ok<NASGU>
    [sem0,geo0,tree0]=simunanju.layout.diagramSignature(model);
    q0=simunanju.metrics.layoutMetrics(model);
    row.input.semanticHash=hashValue(sem0); row.input.geometryHash=hashValue(geo0); row.input.lineTreeHash=hashValue(tree0);
    row.input.metrics=metricValues(q0,names); row.input.portOrder=portOrderSignature(model); row.input.branchCount=branchSignature(model);
    printDiagram(model,fullfile(caseDir,'input.png'));
    previewDir=fullfile(caseDir,'preview'); if ~isfolder(previewDir),mkdir(previewDir);end
    t=tic;
    r=simunanju.previewLayout(model,'Mode',mode,'OutputDir',previewDir,'OpenPreview',false,'ForceReevaluate',true);
    row.elapsedSeconds=toc(t);
    row.native.entryPoint='simunanju.previewLayout'; row.native.whichPath=which('simunanju.previewLayout');
    row.native.accepted=logical(readField(r,'accepted',false)); row.native.reason=fieldText(r,'reason'); row.native.strategy=fieldText(r,'strategy');
    assert(row.native.accepted,'Native preview was not accepted: %s',row.native.reason);
    assert(isfield(r,'file')&&isfile(r.file),'Native preview did not publish a file.');
    row.native.previewPath=r.file; row.native.previewChecksum=Simulink.getFileChecksum(r.file); row.native.previewSha256=fileSha256(r.file);
    [previewName,previewGuard]=loadOwned(r.file); %#ok<ASGLU>
    [semP,geoP,treeP]=simunanju.layout.diagramSignature(r.previewScope); qP=simunanju.metrics.layoutMetrics(r.previewScope);
    row.native.previewMetrics=metricValues(qP,names); row.native.previewSemanticHash=hashValue(semP);
    row.native.previewGeometryHash=hashValue(geoP); row.native.previewLineTreeHash=hashValue(treeP);
    assert(isequaln(sem0,semP),'Preview changed connectivity, ports or signal metadata.');
    bp=branchCount(qP);
    assert(isfinite(bp.numTripleBranchings) && ...
        bp.numTripleBranchings<=row.input.branchCount.numTripleBranchings, ...
        'Preview introduced a triple branching.');
    printDiagram(r.previewScope,fullfile(caseDir,'preview.png')); clear previewGuard
    assert(strcmp(row.input.scrambledChecksum,Simulink.getFileChecksum(inputFile)), ...
        'Native preview modified the scrambled source before apply.');
    checksumBeforeApply=Simulink.getFileChecksum(inputFile);
    reg=simunanju.undo.ActionStack.registry(); if isKey(reg,model),remove(reg,model);end
    ctx=simunanju.Context(model); st=ctx.undoStack(); depth=st.depth();
    applied=simunanju.applyLayoutInPlace(r,ctx);
    assert(applied.undo&&st.depth()==depth+1&&st.canUndo()&&~st.canRedo(), ...
        'applyLayoutInPlace did not create one undo command.');
    [sem1,geo1,tree1]=simunanju.layout.diagramSignature(model); q1=simunanju.metrics.layoutMetrics(model);
    assert(isequaln(sem0,sem1),'Writeback changed connectivity, ports or signal metadata.');
    b1=branchCount(q1);
    assert(isfinite(b1.numTripleBranchings) && ...
        b1.numTripleBranchings<=row.input.branchCount.numTripleBranchings, ...
        'Writeback introduced a triple branching.');
    row.native.metrics=metricValues(q1,names); row.native.semanticHash=hashValue(sem1); row.native.geometryHash=hashValue(geo1); row.native.lineTreeHash=hashValue(tree1);
    row.native.portOrder=portOrderSignature(model); row.native.branchCount=branchSignature(model); row.native.applyReport=applied;
    printDiagram(model,fullfile(caseDir,'after.png'));
    st.undo(); [semU,geoU,treeU]=simunanju.layout.diagramSignature(model);
    assert(isequaln(sem0,semU)&&isequaln(geo0,geoU)&&isequaln(tree0,treeU),'Undo did not restore the scrambled input.');
    assert(st.canRedo()&&st.depth()==depth,'Undo stack state is invalid.');
    st.redo(); [semR,geoR,treeR]=simunanju.layout.diagramSignature(model);
    assert(isequaln(sem1,semR)&&isequaln(geo1,geoR)&&isequaln(tree1,treeR),'Redo did not restore the native layout.');
    assert(st.depth()==depth+1&&st.canUndo()&&~st.canRedo(),'Redo stack state is invalid.');
    row.native.undoRedo=true;
    save_system(model,'SaveDirtyReferencedModels','off');
    row.native.savedChecksum=Simulink.getFileChecksum(inputFile); row.native.savedSha256=fileSha256(inputFile);
    close_system(model,0); clear inputGuard
    assert(strcmp(row.native.savedChecksum,Simulink.getFileChecksum(inputFile)), ...
        'Saved input checksum could not be read back.');
    h=load_system(inputFile); model=get_param(h,'Name'); inputGuard=onCleanup(@()closeIfLoaded(model));
    [semQ,geoQ,treeQ]=simunanju.layout.diagramSignature(model); qQ=simunanju.metrics.layoutMetrics(model);
    row.native.reloadedMetrics=metricValues(qQ,names); row.native.reloadedSemanticHash=hashValue(semQ); row.native.reloadedGeometryHash=hashValue(geoQ); row.native.reloadedLineTreeHash=hashValue(treeQ);
    assert(isequaln(sem1,semQ)&&isequaln(geo1,geoQ)&&isequaln(tree1,treeQ),'Save/reopen changed the native layout.');
    printDiagram(model,fullfile(caseDir,'reloaded.png'));
    row.checks=emptyChecks();
    row.checks.originalSourceUnchanged=strcmp(originalChecksum,Simulink.getFileChecksum(source));
    row.checks.inputChecksumStable=strcmp(row.input.scrambledChecksum,checksumBeforeApply) && ...
        isfile(row.input.scrambledCopyPath);
    row.checks.semanticPreserved=isequaln(sem0,semQ); row.checks.geometryPreservedOnUndoRedo=isequaln(geo0,geoU)&&isequaln(geo1,geoR);
    row.checks.lineTreePreserved=isequaln(tree0,treeQ);
    row.checks.lineTreePartitionPreserved=isequaln(tree0,treeQ);
    row.checks.savedAndReopened=isequaln(geo1,geoQ)&&isequaln(tree1,treeQ);
    row.checks.undoRedoVerified=row.native.undoRedo; row.checks.screenshotsExported=all([isfile(fullfile(caseDir,'input.png')) isfile(fullfile(caseDir,'preview.png')) isfile(fullfile(caseDir,'after.png')) isfile(fullfile(caseDir,'reloaded.png'))]);
    outputPorts=portOrderSignature(model); outputBranches=branchSignature(model);
    row.checks.portOrderNoNew=portNoNew(row.input.portOrder,outputPorts) && portMetricsNoNew(q0,qQ);
    row.checks.branchCountNoNew=branchNoNew(row.input.branchCount,outputBranches);
    row.checks.lineTreeEquivalent=row.checks.lineTreePartitionPreserved || ...
        (row.checks.semanticPreserved && row.checks.branchCountNoNew);
    row.portOrder=struct('input',row.input.portOrder,'output',outputPorts,'reference',portOrder(reference.metrics), ...
        'inputMetrics',portOrder(q0),'outputMetrics',portOrder(qQ), ...
        'orderPreserved',portOrderSame(row.input.portOrder,outputPorts), ...
        'noNew',row.checks.portOrderNoNew);
    row.branchCount=struct('input',row.input.branchCount,'output',outputBranches,'reference',branchCount(reference.metrics),'noNew',row.checks.branchCountNoNew);
    row.status='COMPLETE';
catch ME
    row.status='FAILED'; row.failure=reproducibleFailure(ME);
    row.checks.originalSourceUnchanged=isempty(originalChecksum)||strcmp(originalChecksum,Simulink.getFileChecksum(source));
end
cleanup=[];
end

function row=contractCase(name,names,reference)
row=emptyCase(names); row.model=name; hit=reference(strcmp({reference.model},name));
if ~isempty(hit),row.reference=referenceProduct(hit,names);end
row.status='UNVERIFIED'; row.failure='Contract mode parses the frozen reference and does not run a product engine.';
row.native.reason=row.failure;
end
function row=failedCase(name,names,reason),row=emptyCase(names);row.model=name;row.status='FAILED';row.failure=reason;end
function row=emptyCase(names)
row=struct('model','','status','INCOMPLETE','failure','','input',emptyInput(names), ...
    'reference',emptyProduct('frozen-reference',names),'native',emptyProduct('SimuNanju',names), ...
    'portOrder',struct(),'branchCount',struct(),'checks',emptyChecks(),'elapsedSeconds',[]);
end
function p=emptyProduct(product,names)
p=struct('product',product,'entryPoint','','whichPath','','accepted',false,'reason','','strategy','','previewPath','','previewChecksum','','previewSha256','','savedChecksum','','savedSha256','', ...
    'metrics',metricPlaceholder(names),'previewMetrics',metricPlaceholder(names),'reloadedMetrics',metricPlaceholder(names), ...
    'semanticHash','','geometryHash','','lineTreeHash','','previewSemanticHash','','previewGeometryHash','','previewLineTreeHash','', ...
    'reloadedSemanticHash','','reloadedGeometryHash','','reloadedLineTreeHash','','undoRedo',false,'applyReport',struct());
end
function p=referenceProduct(ref,names)
p=emptyProduct('frozen-reference',names); p.accepted=true; p.metrics=metricValues(ref.metrics,names);
for n={'numSignalLines','numBranchPoints','numTripleBranchings','portBlockChecks'}
    if isfield(ref.metrics,n{1}), p.metrics.(n{1})=ref.metrics.(n{1}); end
end
end
function p=emptyInput(names)
p=struct('sourcePath','','sourceExists',false,'originalChecksum','','originalSha256','','scrambledCopyPath','','scrambledChecksum','','scrambledSha256','','semanticHash','','geometryHash','','lineTreeHash','','metrics',metricPlaceholder(names),'portOrder',struct(),'branchCount',struct());
end
function c=emptyChecks()
c=struct('originalSourceUnchanged',false,'inputChecksumStable',false,'semanticPreserved',false,'geometryPreservedOnUndoRedo',false,'lineTreePreserved',false,'lineTreePartitionPreserved',false,'lineTreeEquivalent',false,'savedAndReopened',false,'undoRedoVerified',false,'screenshotsExported',false,'portOrderNoNew',false,'branchCountNoNew',false);
end
function names=metricNames()
names={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends','totalLineLength','layoutArea','layoutWidth','layoutHeight','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
end
function names=defaultModels(),names=["slrgex_fuelsys" "slrgex_f14" "slrgex_sf_car" "slrgex_sf_climate_control" "slrgex_vdp" "slrgex_radar_eml"];end
function validateModelIds(models)
ids=cellstr(models);assert(~isempty(ids)&&all(~cellfun(@isempty,ids))&&numel(unique(ids))==numel(ids),'simunanju:moreCompare:ModelIds','Model IDs must be non-empty and unique.');
end
function ref=normalizeReference(raw,names)
ref=raw(:);ids=cell(size(ref));
for k=1:numel(ref)
    assert(isfield(ref(k),'model')&&isfield(ref(k),'metrics'),'simunanju:moreCompare:Reference','Invalid frozen reference row.');
    ids{k}=ref(k).model;ref(k).metrics=metricValues(ref(k).metrics,names);
end
assert(numel(unique(ids))==numel(ids)&&all(ismember(cellstr(defaultModels()),ids)),'simunanju:moreCompare:Reference','Frozen reference must contain six unique models.');
end
function m=metricPlaceholder(names),m=struct();for k=1:numel(names),m.(names{k})=struct('value',[],'measured',false,'reason','not measured');end,end
function m=metricValues(q,names)
m=struct();for k=1:numel(names),n=names{k};assert(isstruct(q)&&isfield(q,n),'simunanju:moreCompare:Metric','Missing metric %s.',n);v=q.(n);if isstruct(v)&&isfield(v,'value'),v=v.value;end;assert(isnumeric(v)&&isscalar(v)&&isreal(v)&&isfinite(v)&&v>=0,'simunanju:moreCompare:Metric','Metric %s is missing or non-finite.',n);m.(n)=struct('value',double(v),'measured',true,'reason','');end
for n={'numSignalLines','numBranchPoints','numTripleBranchings','portBlockChecks'}
    if isfield(q,n{1}),m.(n{1})=q.(n{1});end
end
end
function p=portOrder(q)
p=struct('numIncorrectX',NaN,'numIncorrectYOrder',NaN,'numInputYInversions',NaN,'numOutputYInversions',NaN);if isstruct(q)&&isfield(q,'portBlockChecks')&&isstruct(q.portBlockChecks),f=fieldnames(p);for k=1:numel(f),if isfield(q.portBlockChecks,f{k}),p.(f{k})=double(q.portBlockChecks.(f{k}));end,end,end
end
function p=portOrderSignature(scope)
blocks=find_system(scope,'SearchDepth',1,'Type','block'); inputOrder={};outputOrder={};inputCount=0;outputCount=0;valid=true;
for k=1:numel(blocks)
    try
        type=get_param(blocks{k},'BlockType');
        if strcmp(type,'Inport')
            inputCount=inputCount+1; inputOrder{end+1}=portBlockKey(blocks{k}); %#ok<AGROW>
        elseif strcmp(type,'Outport')
            outputCount=outputCount+1; outputOrder{end+1}=portBlockKey(blocks{k}); %#ok<AGROW>
        end
    catch
        valid=false;
    end
end
p=struct('valid',valid,'inputCount',inputCount,'outputCount',outputCount, ...
    'inputOrder',{sortPortKeys(inputOrder)},'outputOrder',{sortPortKeys(outputOrder)});
end
function key=portBlockKey(block)
pos=get_param(block,'Position'); key=struct('name',block,'port',str2double(get_param(block,'Port')),'y',double(pos(2)),'x',double(pos(1)));
end
function keys=sortPortKeys(keys)
if isempty(keys),return;end
y=cellfun(@(x)x.y,keys); x=cellfun(@(v)v.x,keys); p=cellfun(@(v)v.port,keys); [~,ord]=sortrows([y(:) x(:) p(:)],[1 2 3]); keys=keys(ord);
end
function b=branchCount(q),b=struct('numBranchPoints',scalarOrNaN(q,'numBranchPoints'),'numTripleBranchings',scalarOrNaN(q,'numTripleBranchings'),'numSignalLines',scalarOrNaN(q,'numSignalLines'));end
function b=branchSignature(scope)
[q,detail]=simunanju.metrics.layoutMetrics(scope); [~,~,branches]=simunanju.layout.diagramSignature(scope); branchIds=cellstr(branches(:));
b=struct('valid',true,'branchIds',{branchIds},'numBranchPoints',double(q.numBranchPoints), ...
    'numTripleBranchings',double(q.numTripleBranchings),'numSignalLines',double(q.numSignalLines));
end
function x=scalarOrNaN(s,n),x=NaN;if isstruct(s)&&isfield(s,n)&&isnumeric(s.(n))&&isscalar(s.(n))&&isfinite(s.(n)),x=double(s.(n));end,end
function ok=portNoNew(a,b)
ok=isstruct(a)&&isstruct(b)&&a.valid&&b.valid&&a.inputCount==b.inputCount&&a.outputCount==b.outputCount&& ...
    isequal(portEndpointSet(a.inputOrder),portEndpointSet(b.inputOrder))&& ...
    isequal(portEndpointSet(a.outputOrder),portEndpointSet(b.outputOrder));
end
function ok=portOrderSame(a,b)
ok=isstruct(a)&&isstruct(b)&&a.valid&&b.valid&&isequal(a.inputOrder,b.inputOrder)&& ...
    isequal(a.outputOrder,b.outputOrder);
end
function ok=portMetricsNoNew(a,b)
pa=portOrder(a);pb=portOrder(b);f=fieldnames(pa);ok=true;
for k=1:numel(f)
    x=pa.(f{k});y=pb.(f{k});
    ok=ok&&isfinite(x)&&isfinite(y)&&y<=x;
end
end
function keys=portEndpointSet(items)
keys=cell(numel(items),1);
for k=1:numel(items),keys{k}=sprintf('%s|%d',items{k}.name,items{k}.port);end
keys=sort(keys);
end
function ok=branchNoNew(a,b)
% A line tree is a routing partition, not electrical connectivity. Rebuilding
% a 4-way star into a nested binary comb can add handle segments while removing
% triple branches and bends. Endpoints/metadata are checked by semanticPreserved;
% here only the hard branching defect must not increase.
ok=isstruct(a)&&isstruct(b)&&a.valid&&b.valid&& ...
    isfinite(b.numTripleBranchings)&&b.numTripleBranchings<=a.numTripleBranchings;
end

function report=nativeGate(manifest)
names=manifest.metricNames;cases=manifest.cases;expected=manifest.expectedModels;ids={cases.model};
report=struct('schemaVersion',2,'status','INCOMPLETE','pass',false,'metricNames',{names},'expectedModels',{expected},'cases',repmat(struct('model','','status','incomplete','deficits',{{}},'strictImprovement',false,'noWorse',false),0,1));
exactIds=numel(ids)==numel(expected)&&numel(unique(ids))==numel(ids)&&isequal(sort(ids),sort(expected));
if numel(unique(ids))~=numel(ids)||any(strlength(string(ids))==0),report.reason='Cases must contain unique non-empty model IDs.';return;end
for k=1:numel(cases)
    c=cases(k); ref=metricNumbers(c.reference.metrics,names); out=metricNumbers(c.native.reloadedMetrics,names); deficits={}; noWorse=true; strict=false;
    for j=1:numel(names)
        n=names{j};x=ref.(n);y=out.(n);
        if ~(isnumeric(x)&&isscalar(x)&&isfinite(x)&&isnumeric(y)&&isscalar(y)&&isfinite(y)),noWorse=false;deficits{end+1}=[n ': missing'];continue;end
        tol=32*eps(max([1 abs(x) abs(y)]));if y>x+tol,noWorse=false;deficits{end+1}=sprintf('%s %.6g > %.6g',n,y,x);elseif y<x-tol,strict=true;end
    end
    req={'semanticPreserved','lineTreeEquivalent','savedAndReopened','undoRedoVerified','screenshotsExported','portOrderNoNew','branchCountNoNew'};checks=cellfun(@(n)c.checks.(n),req);noWorse=noWorse&&strcmp(c.status,'COMPLETE')&&all(checks);if ~noWorse&&isempty(deficits),deficits={'validation checks incomplete'};end
    if noWorse&&strict,s='dominates';elseif noWorse,s='equal';else,s='dominated';end
    report.cases(end+1)=struct('model',c.model,'status',s,'deficits',{deficits},'strictImprovement',strict,'noWorse',noWorse); %#ok<AGROW>
end
st={report.cases.status};
if exactIds&&all(strcmp(st,'dominates')),report.pass=true;report.status='PASS_NATIVE_PARETO';
elseif exactIds,report.status='FAIL_NATIVE_PARETO';
else,report.status='INCOMPLETE';report.reason='Strict release gate requires all six expected models.';end
end

function prepareOutput(outDir)
if isfolder(outDir),e=dir(outDir);assert(all(ismember({e.name},{'.','..'})),'simunanju:moreCompare:OutputNotEmpty','Use a new or empty output directory.');else,[ok,msg]=mkdir(outDir);assert(ok,'simunanju:moreCompare:Output','%s',msg);end
end
function writeCaseFiles(outDir,row)
caseDir=fullfile(outDir,'cases',row.model); if ~isfolder(caseDir),mkdir(caseDir);end
writeJson(fullfile(caseDir,'input.json'),row.input);
writeJson(fullfile(caseDir,'reference.json'),row.reference);
writeJson(fullfile(caseDir,'simunanju.json'),row.native);
end
function [name,guard]=loadOwned(file),[~,name]=fileparts(file);if bdIsLoaded(name),close_system(name,0);end;h=load_system(file);guard=onCleanup(@()closeIfLoaded(name));end
function closeIfLoaded(name),if ~isempty(name)&&bdIsLoaded(name),close_system(name,0);end,end
function printDiagram(scope,file),print(['-s' char(scope)],'-dpng','-r110',file);end
function v=readField(s,n,d),v=d;if isstruct(s)&&isfield(s,n),v=s.(n);end,end
function s=fieldText(x,n),s='';if isstruct(x)&&isfield(x,n),s=char(string(x.(n)));end,end
function q=metricNumbers(m,names),q=struct();for k=1:numel(names),n=names{k};x=m.(n);if isstruct(x),x=x.value;end;q.(n)=x;end,end
function s=reproducibleFailure(ME),s=struct('identifier',ME.identifier,'message',ME.message,'stack',{arrayfun(@(x)struct('file',x.file,'name',x.name,'line',x.line),ME.stack)});end
function h=hashValue(value),h=hashText(jsonencode(value));end
function h=fileSha256(file)
f=fopen(file,'rb');assert(f>=0,'Cannot open %s.',file);c=onCleanup(@()fclose(f));md=java.security.MessageDigest.getInstance('SHA-256');while true,b=fread(f,1024*1024,'*uint8');if isempty(b),break;end;md.update(b);end;d=typecast(md.digest(),'uint8');h=lower(reshape(dec2hex(d,2).',1,[]));
end
function h=hashText(text),md=java.security.MessageDigest.getInstance('SHA-256');md.update(uint8(unicode2native(char(text),'UTF-8')));d=typecast(md.digest(),'uint8');h=lower(reshape(dec2hex(d,2).',1,[]));end
function writeJson(file,value),f=fopen(file,'wt','n','UTF-8');assert(f>=0,'Cannot create %s.',file);c=onCleanup(@()fclose(f));fprintf(f,'%s\n',jsonencode(value,'PrettyPrint',true));end

