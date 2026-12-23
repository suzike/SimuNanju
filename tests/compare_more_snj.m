function manifest = compare_more_snj(outDir, mode, models)
%COMPARE_MORE_SNJ Create an UNVERIFIED MoRe/SimuNanju evidence contract.
arguments
    outDir (1,1) string = string(fullfile(tempdir, ['more-snj-evidence-' char(datetime('now','Format','yyyyMMdd-HHmmss'))]))
    mode (1,1) string = "skeleton"
    models string = ["slrgex_fuelsys","slrgex_f14","slrgex_sf_car","slrgex_sf_climate_control","slrgex_vdp","slrgex_radar_eml"]
end
if ~ismember(lower(mode),["skeleton","contract"])
    error('simunanju:moreCompare:ExecutionUnavailable','Only skeleton/contract mode is implemented.');
end
if isfolder(outDir)
    entries = dir(outDir);
    if ~all(ismember({entries.name},{'.','..'})), error('simunanju:moreCompare:OutputNotEmpty','Use a new or empty evidence directory: %s',outDir); end
else
    [ok,msg] = mkdir(outDir); assert(ok,'simunanju:moreCompare:Output','%s',msg);
end
root = fileparts(fileparts(mfilename('fullpath'))); addpath(root,'-begin');
metricNames = {'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends','totalLineLength','layoutArea','layoutWidth','layoutHeight','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
manifest = struct('schemaVersion',1,'status','UNVERIFIED','mode',char(mode), ...
    'createdAt',char(datetime('now','TimeZone','local','Format','yyyy-MM-dd''T''HH:mm:ssXXX')), ...
    'environment',environmentSnapshot(root),'seed',7, ...
    'settings',struct('scramble','rng(7) on a private copy','sameInputCopies',true,'saveReopenRequired',true,'openEditorRequiredForMoRe',true), ...
    'metricNames',{metricNames}, ...
    'metricContract','Populate values only after both products run on separate copies of the same scrambled input and both outputs are saved and reopened.', ...
    'limitations',{{'Rendered text boxes are not measured by the current metric engine.','Feedback self-crossing may be unmeasured above the cycle budget.','A skeleton package contains no product result and cannot support a parity claim.'}}, ...
    'cases',repmat(caseManifest('',metricNames),0,1));
for k=1:numel(models)
    filename=char(models(k)); if ~endsWith(filename,'.slx','IgnoreCase',true), filename=[filename '.slx']; end
    [~,slug]=fileparts(filename); slug=regexprep(slug,'[^A-Za-z0-9_.-]','_'); caseDir=fullfile(outDir,'cases',slug); [ok,msg]=mkdir(caseDir); assert(ok,'simunanju:moreCompare:Output','%s',msg);
    row=caseManifest(filename,metricNames); writeJson(fullfile(caseDir,'input.json'),row.input); writeJson(fullfile(caseDir,'more.json'),row.more); writeJson(fullfile(caseDir,'simunanju.json'),row.simunanju); manifest.cases(end+1,1)=row;
end
writeJson(fullfile(outDir,'manifest.json'),manifest);
end
function e=environmentSnapshot(root)
e=struct('matlabRelease',version('-release'),'simulinkPath',which('simulink'),'moreAutoLayoutPath',which('mes.more.api.autoLayout'),'simunanjuPreviewPath',which('simunanju.previewLayout'),'moreVersion','5.13.0 (expected installation)','licenseStatus',ternary(isempty(getenv('MES_LICENSE_FILE')),'missing','configured'),'licenseValueRecorded',false,'repositoryRoot',root);
end
function row=caseManifest(filename,metricNames)
if isempty(filename), row=struct('model','','input',[],'more',[],'simunanju',[]); return; end
source=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos',filename); row=struct('model',filename,'input',struct('status','PENDING','sourcePath',source,'sourceExists',isfile(source),'sourceChecksum','','sourceSha256','','scrambledCopyPath','','scrambledChecksum','','seed',7,'semanticHash','','lineTreeHash','','checks',pendingChecks()),'more',productPlaceholder('MoRe',metricNames),'simunanju',productPlaceholder('SimuNanju',metricNames));
end
function p=productPlaceholder(name,metricNames)
p=struct('product',name,'status','UNVERIFIED','entryPoint','','whichPath','','inputChecksum','','outputChecksum','','reloadedChecksum','','elapsedSeconds',[],'metrics',metricPlaceholder(metricNames),'semanticHash','','reloadedSemanticHash','','lineTreeHash','','reloadedLineTreeHash','','checks',pendingChecks(),'failure','Execution mode is not implemented in this skeleton.');
end
function m=metricPlaceholder(names)
m=struct(); for k=1:numel(names), m.(names{k})=struct('value',[],'measured',false,'reason','pending execution'); end
end
function c=pendingChecks()
c=struct('sourceUnchanged',false,'semanticPreserved',false,'lineTreePreserved',false,'labelsPreserved',false,'annotationsPreserved',false,'savedAndReopened',false,'renderedTextReviewed',false);
end
function writeJson(file,value)
f=fopen(file,'wt','n','UTF-8'); assert(f>=0,'simunanju:moreCompare:Output','Cannot create %s.',file); cleanup=onCleanup(@()fclose(f)); fprintf(f,'%s\n',jsonencode(value,'PrettyPrint',true));
end
function out=ternary(condition,yes,no)
if condition, out=yes; else, out=no; end
end

