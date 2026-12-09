function test_preview_progress()
% Cancel after a valid intermediate candidate: never publish an earlier winner.
folder=tempname; mkdir(folder); [~,u]=fileparts(folder);
mdl=['snj_cancel_' u(end-7:end)]; h=new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() finish(h,folder));
for k=1:2
    add_block('built-in/Constant',sprintf('%s/C%d',mdl,k),'Position',[90 60 125 90]);
end
file=fullfile(folder,[mdl '.slx']); save_system(h,file);
checksum=Simulink.getFileChecksum(file); [a,g]=simunanju.layout.diagramSignature(mdl);
out=fullfile(folder,'previews'); seen=[]; stop=false;
r=simunanju.previewLayout(mdl,'OutputDir',out,'OpenPreview',false, ...
    'Strategies',["separate-x","route-only"],'OnProgress',@mark,'IsCancelled',@wasStopped);
assert(isequal(seen,[0 1]) && r.cancelled && ~r.accepted && isempty(r.file));
assert(numel(r.trials)==1 && r.trials(1).accepted && isempty(r.strategy));
[b,g2]=simunanju.layout.diagramSignature(mdl);
assert(isequaln(a,b) && isequaln(g,g2) && strcmp(checksum,Simulink.getFileChecksum(file)) && strcmp(get_param(mdl,'Dirty'),'off'));
items=dir(out); assert(all(ismember({items.name},{'.','..'})),'Intermediate winner or scratch file survived cancellation.');
fprintf('PASS cancelled after a passing candidate; zero published files; original geometry, disk file and dirty flag unchanged.\n');
    function mark(k,n,~)
        assert(n==2); seen(end+1)=k; stop=(k>=1);
    end
    function tf=wasStopped()
        tf=stop;
    end
end
function finish(h,folder)
if ishandle(h), close_system(h,0); end
if isfolder(folder), rmdir(folder,'s'); end
end
