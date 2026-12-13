function [file,guard]=diagnosticCopy(source,scramble)
%DIAGNOSTICCOPY Each probe owns a uniquely named writable copy, never a demo.
folder=tempname; [ok,msg,id]=mkdir(folder); assert(ok && isempty(id),'%s',msg);
guard=onCleanup(@()rmdir(folder,'s'));
[~,token]=fileparts(folder); name=['snj_diag_' token(end-11:end)];
assert(~bdIsLoaded(name) && isempty(which(name)),'Diagnostic name collision.');
file=fullfile(folder,[name '.slx']); copyfile(source,file); fileattrib(file,'+w');
for d=dir(fullfile(fileparts(source),'*.sldd')).'
    copyfile(fullfile(d.folder,d.name),folder);
end
if ~scramble,return;end
state=rng; restore=onCleanup(@()rng(state));
h=load_system(file); owned=onCleanup(@()close_system(h,0));
blocks=find_system(name,'SearchDepth',1,'Type','block');rng(7,'twister');
for k=1:numel(blocks)
    p=get_param(blocks{k},'Position'); xy=[20+round(rand*900) 20+round(rand*700)];
    set_param(blocks{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off');
end
