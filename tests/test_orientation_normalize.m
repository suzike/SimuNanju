function test_orientation_normalize()
%TEST_ORIENTATION_NORMALIZE R2023b: mirror blocks may be normalised by layout.
% A block drawn Orientation='left' has its input pins on the right. Two
% right-facing ports cannot be joined without a loop at any x ordering, so the
% column layout mirrors such blocks. Orientation is graphical: port numbers,
% parameters and connectivity must stay identical, and the semantic signature
% must not change.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_on_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup=onCleanup(@() closeIfLoaded(mdl)); %#ok<NASGU>
add_block('built-in/Inport',[mdl '/u'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[mdl '/mirror'],'Position',[120 95 160 125], ...
    'Orientation','left','Gain','2');
add_block('built-in/Gain',[mdl '/plain'],'Position',[240 95 280 125],'Gain','3');
add_block('built-in/Outport',[mdl '/y'],'Position',[360 100 390 114]);
add_line(mdl,'u/1','mirror/1','autorouting','on');
add_line(mdl,'mirror/1','plain/1','autorouting','on');
add_line(mdl,'plain/1','y/1','autorouting','on');
before=simunanju.layout.diagramSignature(mdl);
assert(strcmp(get_param([mdl '/mirror'],'Orientation'),'left'),'Test setup lost the mirror orientation.');
[count,restore]=simunanju.layout.normalizeOrientation(mdl);
assert(count==1,'Expected exactly one flipped block, got %d.',count);
assert(strcmp(get_param([mdl '/mirror'],'Orientation'),'right'),'Mirror block was not normalised.');
assert(strcmp(get_param([mdl '/plain'],'Orientation'),'right'),'Right-oriented block changed.');
% Flipping is graphical: the semantic signature (endpoints, parameters,
% port kinds) must be identical, because it no longer carries Orientation.
after=simunanju.layout.diagramSignature(mdl);
assert(isequaln(before,after),'Orientation normalisation changed the semantic signature.');
% Connectivity and port numbering survive the mirror.
ph=get_param([mdl '/mirror'],'PortHandles');
assert(numel(ph.Inport)==1 && numel(ph.Outport)==1,'Port count changed.');
assert(get_param(ph.Inport(1),'Line')>0 && get_param(ph.Outport(1),'Line')>0,'Wiring was lost.');
% Restore must put the original orientation back (used when a trial is rejected).
restore();
assert(strcmp(get_param([mdl '/mirror'],'Orientation'),'left'),'Restore did not undo the flip.');
% A scope with no mirror block reports zero and changes nothing.
[count2,restore2]=simunanju.layout.normalizeOrientation(mdl,'plain');
assert(count2==0,'A right-oriented block was counted as flipped.');
restore2();
fprintf('test_orientation_normalize: all assertions passed\n');
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end
