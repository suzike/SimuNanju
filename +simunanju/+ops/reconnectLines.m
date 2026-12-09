function reconnectLines(~,~)
%RECONNECTLINES Retired: deleting and rebuilding branches loses signal metadata.
% Fail explicitly rather than silently editing (or silently leaving) a diagram.
error('simunanju:ops:Retired','不再支持删线重建。请用 simunanju.previewLayout(sys,''Strategies'',"route-only") 在副本上重排既有信号线。');
end
