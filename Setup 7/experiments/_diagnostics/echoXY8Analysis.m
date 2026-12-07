% echoXY8Analysis  The 7 Dec 2026 Hahn and XY8-8 runs (notes/decoupling.md D4): every XY8 run
% overlaid, normalised to the Hahn echo at tau = 1 us, and the collapse's bumps split into the
% two projections and their sum. Offline, from the autosaves.
warning('off', 'all');
H = loadEcho('20261207_134251'); d0 = mean(H.diff(1:2));
runs = {'20261207_140030', '20261207_135928', '20261207_141148', '20261207_142009', ...
        '20261207_142758', '20261207_140319', '20261207_135644'};
figure('Name', 'XY8-8, 7 Dec'); hold on
for k = 1:numel(runs)
    D = loadEcho(runs{k});
    plot(D.tau, D.diff/d0, '.-', 'DisplayName', sprintf('%s (%d repeats)', runs{k}(10:15), D.rep));
end
legend; grid on; xlabel('\tau (\mus)'); ylabel('(|0> - |1>) / Hahn at \tau = 1 \mus')

% The bumps: residual from a Gaussian collapse, per projection and summed
D = loadEcho('20261207_140030');
g = 0.979*exp(-(16*D.tau/35.7).^2).*exp(-(16*D.tau/477).^1.03);
mid = mean(D.y1 + D.y0)/2;
r1 = D.y1 - (mid - g*d0/2); r0 = D.y0 - (mid + g*d0/2); s = D.y0 + D.y1 - mean(D.y0 + D.y1);
fprintf('corr(|0> residual, -|1> residual) = %.2f; rms of the sum %.1e against %.1e of the difference\n', ...
        corr(r0(:), -r1(:)), rms(s), rms(r0 - r1));
figure('Name', 'XY8 collapse bumps'); plot(D.tau, r0, 'o-', D.tau, r1, 's-', D.tau, s, 'k.-'); grid on
legend('|0> residual', '|1> residual', 'sum (common mode)'); xlabel('\tau (\mus)'); ylabel('residual (signal / reference)')

function d = loadEcho(stamp)
    S = load(['C:\lab\Saves\Setup 7\_AutoSave\AWG Echo_' stamp '.mat']); e = S.myStruct.AWGEcho;
    s = e.signal(:, :, 1:e.currIter);
    y1 = squeeze(s(1,:,:)./s(2,:,:)); y0 = squeeze(s(3,:,:)./s(4,:,:));
    d.tau = e.tau(:)'; d.rep = e.repeats; d.e = e;
    d.y1 = mean(y1, 2)'; d.y0 = mean(y0, 2)'; d.diff = d.y0 - d.y1;
end
