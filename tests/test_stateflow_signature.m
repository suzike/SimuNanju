function test_stateflow_signature()
%TEST_STATEFLOW_SIGNATURE Chart fingerprints must survive save/reload and react to edits.
% Uses the State Transition Table demo shipped with MATLAB. Skips when the demo
% or Stateflow is unavailable.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
src=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos','slrgex_stt_boiler.slx');
if ~isfile(src)
    fprintf('test_stateflow_signature: SKIP (demo model not installed)\n');
    return
end
folder=tempname; mkdir(folder);
[~,token]=fileparts(folder);
model=['snj_stt_' token(end-11:end)]; mf=['snj_mf_' token(end-11:end)];
assert(~bdIsLoaded(model) && ~bdIsLoaded(mf));
cleanup=onCleanup(@() cleanupFolder(folder,model,mf));
dst=fullfile(folder,[model '.slx']); copyfile(src,dst); fileattrib(dst,'+w');
h=load_system(dst);
s1=simunanju.layout.diagramSignature(model);
assert(~isempty(s1.chartMetadata),'No chart fingerprint was recorded.');
save_system(h,'SaveDirtyReferencedModels','off'); close_system(h,0);
h=load_system(dst); s2=simunanju.layout.diagramSignature(get_param(h,'Name'));
assert(isequaln(s1,s2),'Chart fingerprint changed across save/reload.');
r=sfroot(); charts=r.find('-isa','Stateflow.StateTransitionTableChart');
keep=arrayfun(@(c) startsWith(string(c.Path),string(model)+"/"),charts);
charts=charts(keep); assert(~isempty(charts),'Stateflow chart object not found.');
trs=charts(1).find('-isa','Stateflow.Transition'); assert(~isempty(trs));
trs(1).LabelString=[trs(1).LabelString ' [sigtest]'];
save_system(h,'SaveDirtyReferencedModels','off'); close_system(h,0);
h=load_system(dst); s3=simunanju.layout.diagramSignature(get_param(h,'Name'));
assert(~isequaln(s1,s3),'A transition label edit was not detected.');
% MATLAB Function blocks: the stored script is part of the signature too.
close_system(h,0);
mfFile=fullfile(folder,[mf '.slx']);
new_system(mf,'Model','ErrorIfShadowed');
add_block('simulink/User-Defined Functions/MATLAB Function',[mf '/F'],'Position',[40 40 120 100]);
cfg=get_param([mf '/F'],'MATLABFunctionConfiguration');
cfg.FunctionScript=sprintf('function y = fcn(u)\ny = u;');
save_system(mf,mfFile); close_system(mf,0);
h=load_system(mfFile); m1=simunanju.layout.diagramSignature(get_param(h,'Name'));
assert(any(contains(m1.chartMetadata,'P|')),'MATLAB Function script was not fingerprinted.');
save_system(h,'SaveDirtyReferencedModels','off'); close_system(h,0);
h=load_system(mfFile); m2=simunanju.layout.diagramSignature(get_param(h,'Name'));
assert(isequaln(m1,m2),'MATLAB Function fingerprint changed across save/reload.');
cfg=get_param([get_param(h,'Name') '/F'],'MATLABFunctionConfiguration');
cfg.FunctionScript=sprintf('function y = fcn(u)\ny = 2*u;');
save_system(h,'SaveDirtyReferencedModels','off'); close_system(h,0);
h=load_system(mfFile); m3=simunanju.layout.diagramSignature(get_param(h,'Name'));
assert(~isequaln(m1,m3),'A MATLAB Function script edit was not detected.');
close_system(h,0);
fprintf('test_stateflow_signature: all assertions passed (%d chart entries)\n',numel(s1.chartMetadata));
end

function cleanupFolder(folder,model,mf)
if bdIsLoaded(model), close_system(model,0); end
if bdIsLoaded(mf), close_system(mf,0); end
if isfolder(folder), rmdir(folder,'s'); end
end
