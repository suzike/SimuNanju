function evidence = run_complex_preview_test(outDir,channels,showModel,sourceFixture,mode)
%RUN_COMPLEX_PREVIEW_TEST Run the benchmark, optionally replaying a frozen fixture.
% The optional fourth argument is an existing make_complex_fixture SLX. Its
% bytes are copied to a new file; an open model of the same name is not reused.
arguments
    outDir (1,1) string
    channels (1,1) double {mustBeInteger,mustBePositive} = 16
    showModel (1,1) logical = true
    sourceFixture (1,1) string = ""
    mode (1,1) string {mustBeMember(mode,["auto","refine","complete"])} = "auto"
end
assert(strcmp(version('-release'),'2023b'),'This benchmark targets R2023b.');
if ~isfolder(outDir), [ok,msg]=mkdir(outDir); assert(ok,'%s',msg); end
[ok,a]=fileattrib(char(outDir)); assert(ok); folder=tempname(a.Name); mkdir(folder);
if strlength(sourceFixture)==0
    [mdl,scope]=make_complex_fixture(folder,channels);
else
    [~,tag]=fileparts(folder); mdl=['snj_replay_' tag(end-9:end)];
    assert(~bdIsLoaded(mdl) && isempty(which(mdl)),'Replay model name collision.');
    file=fullfile(folder,[mdl '.slx']); [ok,msg]=copyfile(sourceFixture,file); assert(ok,'%s',msg);
    assert(strcmp(Simulink.getFileChecksum(sourceFixture),Simulink.getFileChecksum(file)),'The baseline bytes must match.');
    load_system(file); scope=[mdl '/Tracking/ChannelBank'];
end
sourceFile=get_param(mdl,'FileName');
file0=readBytes(sourceFile); [sem0,geom0]=simunanju.layout.diagramSignature(scope);
stop=str2double(get_param(mdl,'StopTime')); assert(isfinite(stop)&&stop>0,'The fixture must have finite StopTime.');
stop=min(stop,5);  % bounded even for a future fixture with a long stop time
[t0,v0,l0]=sample(mdl,stop); assert(any(cellfun(@(v) numel(v)>1 && max(v(:))>min(v(:)),v0)),'Trivial reference output.');
clockStart=tic; r=simunanju.previewLayout(scope,'OutputDir',folder,'OpenPreview',false,'Mode',mode); elapsed=toc(clockStart);
assert(strcmp(r.mode,mode),'Test ran a different layout mode than requested.');
[sem1,geom1]=simunanju.layout.diagramSignature(scope);
assert(isequaln(sem1,sem0)&&isequaln(geom0,geom1)&&isequal(file0,readBytes(sourceFile))&&strcmp(get_param(mdl,'Dirty'),'off'),'Source changed.');
allBlocks=find_system(mdl,'FollowLinks','off','LookUnderMasks','none','Type','Block');
evidence=struct('matlab',version,'simulink',getfield(ver('Simulink'),'Version'),'source',sourceFile,'scope',scope, ...
    'mode',char(mode),'channels',channels,'elapsedSeconds',elapsed,'sourceChecksum',Simulink.getFileChecksum(sourceFile), ...
    'modelBlockCount',numel(allBlocks),'scopeBlockCount',numel(sem0.blocks),'sourceFileUnchanged',true, ...
    'sourceGeometryUnchanged',true,'accepted',r.accepted,'strategy',r.strategy,'trials',r.trials,'stability',r.stability, ...
    'before',r.baseline,'after',r.metrics,'previewFile',r.file,'review','','folder',folder);
if strlength(sourceFixture)>0, evidence.frozenFixture=char(sourceFixture); end
errors=find(~cellfun(@isempty,{r.trials.errorId}));
if ~isempty(errors)
    writeEvidence(evidence); error('simunanju:test:CandidateError','%s: %s',r.trials(errors(1)).strategy,r.trials(errors(1)).reason);
end
if ~r.accepted
    writeEvidence(evidence); error('simunanju:test:NoImprovement','No acceptable layout in this fixture; see %s.',folder);
end
h=load_system(r.file); newRoot=get_param(h,'Name');
assert(isequaln(sem0,simunanju.layout.diagramSignature(r.previewScope)),'Endpoint or metadata mismatch after reloading.');
[t1,v1,l1]=sample(newRoot,stop);
assert(isequal(l0,l1) && numel(v0)==numel(v1),'Output/logged signal set changed.');
worst=0; samples=0;
for i=1:numel(v0)
    assert(isequal(t0{i},t1{i}),'Output time grid differs: %s',l0{i});
    assert(isequal(size(v0{i}),size(v1{i}))&&all(isfinite(v1{i}(:))),'Invalid output: %s',l0{i});
    worst=max(worst,max(abs(v0{i}(:)-v1{i}(:)))); samples=samples+numel(v0{i});
end
assert(worst<=1e-12,'Signals diverged by %.8g.',worst);
counts=cellfun(@numel,t0); assert(all(counts==129) && samples==(channels+2)*129,'Incomplete channel or probe evidence.');
evidence.connectionsAndPortPropertiesEqual=true; evidence.signalNames=l0;
evidence.stopTime=stop; evidence.sampleTimes=counts(1); evidence.scalarSamplesCompared=samples; evidence.maxAbsSignalError=worst;
r.validation=struct('modelBlockCount',evidence.modelBlockCount,'channels',channels,'ticks',counts(1), ...
    'samples',samples,'maxError',worst,'elapsed',elapsed);
evidence.review=simunanju.writeLayoutReview(r,fullfile(folder,'review'));
writeEvidence(evidence);
if showModel
    open_system(r.previewScope,'window'); set_param(r.previewScope,'ZoomFactor','FitSystem'); drawnow;
else
    close_system(h,0); close_system(mdl,0);
end
fprintf('PASS R2023b: %d blocks (%d in scope), %d signals, %d scalar samples, max abs error %.3g\n', ...
    evidence.modelBlockCount,evidence.scopeBlockCount,numel(l0),samples,worst);
fprintf('before -> after: overlaps %d -> %d; through-block %d -> %d; crossings %d -> %d; bends %d -> %d; length %.0f -> %.0f\n', ...
    r.baseline.numBlockOverlaps,r.metrics.numBlockOverlaps,r.baseline.numLinesCrossingBlocks,r.metrics.numLinesCrossingBlocks, ...
    r.baseline.numCrossings,r.metrics.numCrossings,r.baseline.numBends,r.metrics.numBends,r.baseline.totalLineLength,r.metrics.totalLineLength);
fprintf('review: %s\n',evidence.review);
end
function [times,values,names]=sample(mdl,stop)
out=sim(mdl,'StopTime',num2str(stop,17),'ReturnWorkspaceOutputs','on', ...
    'SaveOutput','on','OutputSaveName','yout','SaveFormat','Dataset','SignalLogging','on','SignalLoggingName','logsout');
times={}; values={}; names={};
for var={'yout','logsout'}
    if ~ismember(var{1},out.who), continue; end
    signals=out.get(var{1}); assert(isa(signals,'Simulink.SimulationData.Dataset'),'Unexpected output format.');
    for k=1:signals.numElements
        signal=signals.getElement(k); ts=signal.Values; assert(isa(ts,'timeseries'),'Fixture signals must be scalar/vector timeseries.');
        times{end+1}=ts.Time; values{end+1}=double(ts.Data); names{end+1}=[var{1} ':' char(signal.Name)]; %#ok<AGROW>
    end
end
assert(~isempty(values) && all(cellfun(@(v) ~isempty(v)&&all(isfinite(v(:))),values)),'No finite observed outputs.');
[names,ix]=sort(names); times=times(ix); values=values(ix);
end
function bytes=readBytes(file)
f=fopen(file,'rb'); assert(f>=0); c=onCleanup(@() fclose(f)); %#ok<NASGU>
bytes=fread(f,inf,'*uint8');
end
function writeEvidence(e)
f=fopen(fullfile(e.folder,'measurements.json'),'wt','n','UTF-8'); assert(f>=0); c=onCleanup(@() fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(e,'PrettyPrint',true));
end
