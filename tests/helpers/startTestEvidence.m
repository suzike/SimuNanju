function [record,runDir] = startTestEvidence(outDir,stem)
% Every invocation owns its files, even if two callers specify the same outDir.
% The legacy outDir/stem.json is the last completed run, never a partial write.
if ~isfolder(outDir), [ok,msg]=mkdir(outDir); assert(ok,'%s',msg); end
[ok,attr]=fileattrib(char(outDir)); assert(ok && attr.directory,'Invalid output directory.');
runDir=tempname(attr.Name); [ok,msg,id]=mkdir(runDir); assert(ok && isempty(id),'%s',msg);
name=[stem '.json']; progress=fullfile(runDir,name); latest=fullfile(attr.Name,name);
fprintf('Run evidence: %s\n',progress);
record=@checkpoint;
    function checkpoint(rows,finished)
        text=jsonencode(rows,'PrettyPrint',true);
        writeJson(progress,text);
        if finished, writeJson(latest,text); end
    end
end

function writeJson(file,text)
pending=tempname(fileparts(file));
f=fopen(pending,'wt','n','UTF-8'); assert(f>=0,'Cannot write %s.',pending);
try
    assert(fprintf(f,'%s\n',text)>0,'Cannot write %s.',pending);
    assert(fclose(f)==0,'Cannot close %s.',pending); f=-1;
    [ok,msg]=movefile(pending,file,'f'); assert(ok,'%s',msg);
catch ME
    if f>=0 && any(fopen('all')==f), fclose(f); end
    if isfile(pending), delete(pending); end
    rethrow(ME);
end
end
