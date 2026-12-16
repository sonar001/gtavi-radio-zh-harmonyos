export const scan: (indexPath: string, wav: ArrayBuffer) => string;
export const listen: (paths: string, pcm: ArrayBuffer) => string;
export const closeLive: () => void;
