function types = resizableTypes()
%RESIZABLETYPES Block types a layout candidate may change the HEIGHT of.
%   Resizing is a purely graphical edit - the icon scales and the ports
%   re-space, while parameters, connectivity and port numbering are unchanged.
%   It is the only way to fix a port pitch that is too fine for the wires to
%   land on (a 30px Sum with five inputs spaces them 5px apart).
%   Width is never changed: column widths feed the layer geometry.
%   Inport/Outport are excluded because they are positioned by their own pass.
types = ["Sum","Product","Gain","Logical Operator","Relational Operator","MinMax", ...
    "BusSelector","BusCreator","Mux","Demux","SubSystem","UnitDelay","DiscreteFilter", ...
    "Trigonometry","Math Function","Switch","Saturate","Abs","Sign","Bias","Display", ...
    "Constant","Integrator","Transfer Fcn","State-Space","Zero-Order Hold","Delay"];
end
