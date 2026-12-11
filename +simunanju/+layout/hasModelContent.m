function tf = hasModelContent(b)
%HASMODELCONTENT True when a block owns Simulink blocks inside this model.
%   Used to decide whether a block may be resized: a plain subsystem's height
%   is tied to the coordinates of its children, but a Stateflow chart keeps its
%   content in the chart's own coordinate space - resizing the block only
%   re-spaces its ports, which is exactly what port alignment needs.
%
%   find_system(...,'LookUnderMasks','all') returns a chart's internal state
%   shadows, so the block type has to be checked before searching.
tf = false;
sf = '';
try
    sf = get_param(b,'SFBlockType');
catch
end
if any(strcmpi(sf,{'Chart','State Transition Table','Truth Table'}))
    return
end
tf = ~isempty(find_system(b,'SearchDepth',1,'LookUnderMasks','all', ...
    'FollowLinks','off','Type','block'));
end
