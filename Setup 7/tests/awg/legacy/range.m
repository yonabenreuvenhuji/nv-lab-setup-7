function r = range(x)
%RANGE TEST-ONLY stand-in for the Statistics Toolbox range(), which this PC does not have.
% Only the legacy capture driver calls it (range of a vector of lengths).
    r = max(x) - min(x);
end
