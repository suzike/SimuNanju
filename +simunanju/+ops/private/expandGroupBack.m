function expandGroupBack(sub,before)
% Native expansion can turn a previously free pin into a short dangling line.
% captureWiring accepted only complete nets on this layer before grouping.
sys=before.scope;
assert(getSimulinkBlockHandle(char(sub))>0 && strcmp(get_param(char(sub),'Parent'),sys), ...
    'simunanju:subsystem:Conflict','Grouped subsystem is missing.');
prior=find_system(sys,'SearchDepth',1,'FindAll','on','Type','line');
Simulink.BlockDiagram.expandSubsystem(char(sub),'CreateArea','off');
lines=find_system(sys,'SearchDepth',1,'FindAll','on','Type','line');
for l=reshape(setdiff(lines,prior),1,[])
    if ~ishandle(l) || any(get_param(l,'LineChildren')>0),continue;end
    if ~any(get_param(l,'DstPortHandle')>0) || ...
            (get_param(l,'LineParent')<=0 && ~any(get_param(l,'SrcPortHandle')>0))
        delete_line(l);
    end
end
restoreWiring(before);
end
