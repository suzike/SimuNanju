function test_virtual_links()
%TEST_VIRTUAL_LINKS Standalone R2023b regression on an unsaved, uncompiled model.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag] = fileparts(tempname); mdl = matlab.lang.makeValidName(['snj_vl_' tag]);
new_system(mdl,'Model','ErrorIfShadowed');
cleanup = onCleanup(@() close_system(mdl,0)); %#ok<NASGU>
empty = simunanju.layout.virtualLinks(simunanju.layout.buildGraph(mdl));
assert(isequal(empty.tags,zeros(0,2)) && isequal(empty.bus,zeros(0,4)));

child = [mdl '/Child']; add_block('built-in/SubSystem',child);
add_block('built-in/Goto',[mdl '/Send'],'GotoTag','route','TagVisibility','local');
add_block('built-in/From',[mdl '/Read1'],'GotoTag','route');
add_block('built-in/From',[mdl '/Read2'],'GotoTag','route');
add_block('built-in/From',[mdl '/WrongCase'],'GotoTag','Route');
add_block('built-in/Goto',[mdl '/Global'],'GotoTag','shared','TagVisibility','global');
add_block('built-in/From',[mdl '/GlobalRead'],'GotoTag','shared');
add_block('built-in/Goto',[mdl '/Scoped'],'GotoTag','area','TagVisibility','scoped');
add_block('built-in/From',[mdl '/ScopedRead'],'GotoTag','area');
add_block('built-in/Goto',[mdl '/Dup1'],'GotoTag','ambiguous','TagVisibility','local');
add_block('built-in/Goto',[mdl '/Dup2'],'GotoTag','ambiguous','TagVisibility','local');
add_block('built-in/From',[mdl '/DupRead'],'GotoTag','ambiguous');
add_block('built-in/From',[child '/CrossRead'],'GotoTag','shared');
add_block('built-in/From',[child '/LocalRead'],'GotoTag','route');
[v,id] = extract(mdl);
assert(isequal(sortrows(v.tags),sortrows([id('Send') id('Read1'); id('Send') id('Read2')])));
assert(isequal(v.bus,zeros(0,4)));
v = extract(child);
assert(isequal(v.tags,zeros(0,2)),'A parent tag leaked into its child.');
% The same spelling can independently resolve in each layer.
add_block('built-in/Goto',[child '/LocalSend'],'GotoTag','route','TagVisibility','local');
[v,id] = extract(child);
assert(isequal(v.tags,[id('LocalSend') id('LocalRead')]));
checkBus(mdl,child);
fprintf('test_virtual_links: all assertions passed\n');
end

function checkBus(mdl,child)
% A second selector sees the very same bus, but only across an Inport.
add_block('built-in/Inport',[child '/BusIn'],'Position',[25 60 55 74]);
add_block('built-in/BusSelector',[child '/Remote'],'OutputSignals','east','Position',[130 40 150 90]);
add_block('built-in/Terminator',[child '/Sink'],'Position',[220 55 240 75]);
add_line(child,'BusIn/1','Remote/1'); add_line(child,'Remote/1','Sink/1');
set_param(child,'Position',[420 360 520 420]);
add_block('built-in/Demux',[mdl '/Source'],'Outputs','2','Position',[45 40 55 95]);
add_block('built-in/Constant',[mdl '/West'],'Position',[30 125 60 155]);
add_block('built-in/Inport',[mdl '/Boundary'],'Position',[30 190 60 204]);
add_block('built-in/Constant',[mdl '/Unnamed'],'Position',[30 230 60 260]);
add_block('built-in/BusCreator',[mdl '/Nested'],'Inputs','2','Position',[130 285 150 335]);
add_block('built-in/BusCreator',[mdl '/Pack'],'Inputs','5','Position',[220 45 240 325]);
add_block('built-in/BusSelector',[mdl '/Pick'],'Position',[340 45 360 325], ...
    'OutputSignals','west,boundary,east,group.east,missing,signal4');
add_block('built-in/Sum',[mdl '/Sum'],'Inputs','++','Position',[560 55 600 135]);
add_block('built-in/Terminator',[mdl '/Tap'],'Position',[560 155 580 175]);
add_block('built-in/Outport',[mdl '/Out'],'Position',[665 45 695 59]);
east = add_line(mdl,'Source/2','Pack/1'); set_param(east,'Name','east');
add_line(mdl,'Source/2','Nested/1','autorouting','on');
set_param(add_line(mdl,'West/1','Pack/2'),'Name','west');
boundary = add_line(mdl,'Boundary/1','Pack/3'); set_param(boundary,'Name','boundary');
add_line(mdl,'Unnamed/1','Pack/4');
set_param(add_line(mdl,'Nested/1','Pack/5'),'Name','group');
add_line(mdl,'Pack/1','Pick/1'); add_line(mdl,'Pack/1','Child/1','autorouting','on');
add_line(mdl,'Pick/1','Sum/1'); add_line(mdl,'Pick/1','Out/1','autorouting','on');
add_line(mdl,'Pick/3','Sum/2'); add_line(mdl,'Pick/3','Tap/1','autorouting','on');
for k = [2 4 5 6]
    name = sprintf('Reject%d',k); y = 125+35*k;
    add_block('built-in/Terminator',[mdl '/' name],'Position',[560 y 580 y+20]);
    add_line(mdl,sprintf('Pick/%d',k),[name '/1']);
end
[v,id] = extract(mdl);
eastRows = [id('Source') id('Sum') 2 2; id('Source') id('Tap') 2 1];
expected = [eastRows; id('West') id('Sum') 1 1];
[rows,order] = sortrows(v.bus); [want,ix] = sortrows(expected);
assert(isequal(rows,want),'Wrong element, fan-out, or real endpoint port.');
paths = ["east";"east";"west"];
assert(isequal(v.busPaths(order),paths(ix)));
assert(size(v.tags,1)==2,'The child sender interfered with a parent tag.');
v = extract(child); assert(isequal(v.bus,zeros(0,4)),'Crossed a subsystem boundary.');
% Boundary inputs do not appear in G.edges, but still count for uniqueness.
set_param(boundary,'Name','west');
v = extract(mdl); assert(isequal(sortrows(v.bus),sortrows(eastRows)));
source = get_param([mdl '/Source'],'PortHandles');
set_param(get_param(source.Outport(2),'Line'),'Name','');
v = extract(mdl); assert(isequal(v.bus,zeros(0,4)) && isequal(v.busPaths,strings(0,1)));
end

function [v,id] = extract(scope)
g = simunanju.layout.buildGraph(scope); original = g;
[sem,geo,branches] = simunanju.layout.diagramSignature(scope);
mdl = bdroot(scope); set_param(mdl,'Dirty','off');
v = simunanju.layout.virtualLinks(g);
assert(isequaln(g,original) && strcmp(get_param(mdl,'Dirty'),'off'));
[a,b,c] = simunanju.layout.diagramSignature(scope);
assert(isequaln(sem,a) && isequaln(geo,b) && isequaln(branches,c),'Extraction edited the model.');
id = @(name) find(strcmp(g.blocks,[scope '/' name]));
end
