function test_dirty_linked_preview()
%TEST_DIRTY_LINKED_PREVIEW R2023b regression for safe shipped library leaves.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_dl_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
folder=tempname; mkdir(folder); folderCleanup=onCleanup(@() rmdir(folder,'s')); %#ok<NASGU>
add_block('built-in/Constant',[mdl '/A'],'Position',[40 40 90 80],'Value','1');
noise='simulink/Sources/Band-Limited White Noise';
n=add_block(noise,[mdl '/Noise'],'Position',[160 35 220 85]);
assert(strcmp(get_param(n,'StaticLinkStatus'),'resolved'),'Test setup: link is not resolved.');
add_block('built-in/Outport',[mdl '/O'],'Position',[320 40 350 54]);
add_line(mdl,'Noise/1','O/1','autorouting','on');
set_param(mdl,'Dirty','on');
r=simunanju.previewCurrentDiagram(mdl,'OutputDir',folder,'OpenPreview',false, ...
    'Strategies',"port-layers");
assert(strcmp(r.kind,'diagram-only'),'Dirty linked preview returned the wrong kind.');
assert(any(strcmp(r.sourceScope,mdl)),'Preview did not use the live dirty scope.');
fprintf('test_dirty_linked_preview: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
