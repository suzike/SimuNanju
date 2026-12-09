classdef StateBox < handle
%STATEBOX Mutable holder shared by undo/redo closures.
    properties
        Value
    end
    methods
        function obj=StateBox(v)
            if nargin>0, obj.Value=v; end
        end
    end
end
