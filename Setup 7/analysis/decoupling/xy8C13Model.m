% xy8C13Model  The expected XY8-8 signal at 38 G from a natural 13C bath alone (notes/decoupling.md D3).
% Taminiau et al. PRL 109, 137602 (2012) per nucleus, random 1.1% bath 0.3-3 nm, 300 NVs; the same model
% with the Hahn formula gives the 29 Nov revivals (collapse at tau 12.3 us, full at 24.6). Offline, writes xy8expect.png.
rng(1); fL = 10.705e6*38e-4; tau = (0.5:0.05:30)*1e-6;
C = simC(fL, tau); t = 16*tau*1e6; T = tau*1e6;
f = figure('Visible','off','Position',[100 100 880 450]); hold on
plot(T, C, 'Color', [0.6 0.6 0.6], 'LineWidth', 1.2)
plot(T, C.*exp(-t/224), 'LineWidth', 2)
xline(2.28, '--', '29 Nov 1/e (36.5 \mus of evolution)', 'LabelVerticalAlignment','middle');
xline(1e6/fL, ':', '\tau = 1/f_L = 24.6 \mus: revival', 'LabelVerticalAlignment','middle');
xline(15, '-.', 'run script stops (\tau = 15)', 'LabelVerticalAlignment','bottom');
xlabel('\tau, half the \pi spacing (\mus)'); ylabel('coherence, normalised')
legend('^{13}C only (no other decoherence)', '\times e^{-16\tau / 224 \mus} (Hahn T_2, illustrative)', 'Location', 'north')
title('XY8-8 at 38 G, natural ^{13}C bath (ensemble of 300 NVs)'); ylim([-0.05 1.05]); grid on
exportgraphics(f, 'xy8expect.png', 'Resolution', 130);
w = T(C > 0.5 & T > 20); fprintf('revival above 0.5 from %.2f to %.2f us\n', min(w), max(w));
function C = simC(fL, tau)
  nNV = 300; M = zeros(nNV, numel(tau)); N = 8;
  for k = 1:nNV
    n = round(1.94*4/3*pi*(3^3-0.3^3)); u = randn(n,3); u = u./vecnorm(u,2,2);
    r = (0.3^3 + rand(n,1)*(3^3-0.3^3)).^(1/3); c = u(:,3); A = 19.9e3./r.^3;
    Apar = A.*(3*c.^2-1); Aper = 3*A.*c.*sqrt(1-c.^2); Mk = ones(size(tau));
    for j = 1:n
      w0 = 2*pi*fL; w1 = 2*pi*sqrt((fL+Apar(j))^2+Aper(j)^2); mz = (fL+Apar(j))*2*pi/w1; mx = Aper(j)*2*pi/w1;
      a = w0*tau; b = w1*tau; cphi = cos(a).*cos(b) - mz*sin(a).*sin(b); phi = acos(max(-1,min(1,cphi)));
      nn = mx^2*(1-cos(a)).*(1-cos(b))./(1+cphi+eps); Mk = Mk .* (1 - nn.*sin(N*phi/2).^2);
    end
    M(k,:) = Mk;
  end
  C = mean(M,1);
end
