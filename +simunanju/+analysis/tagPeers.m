function peers=tagPeers(block)
%TAGPEERS Use Simulink's resolved visibility, not a model-wide text match.
% R2023b returns a struct with an empty handle when no sender is visible.
switch get_param(block,'BlockType')
    case 'From'
        info=get_param(block,'GotoBlock');
    case 'Goto'
        info=get_param(block,'FromBlocks');
    otherwise
        error('simunanju:analysis:NotTag','Expected a Goto or From block.');
end
peers=zeros(0,1);
if isempty(info),return;end
assert(isstruct(info) && isfield(info,'handle'),'simunanju:analysis:TagResolution', ...
    'Cannot resolve the signal tag in this diagram.');
peers=reshape([info.handle],[],1); peers=peers(peers>0);
end
