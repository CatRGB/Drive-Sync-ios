import SwiftUI

struct StatusBanner: View {
    let data: StatusBannerData
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: data.icon)
                .font(.title3)
                .foregroundStyle(data.style.tint)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(data.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                
                if let subtitle = data.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: 520)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(radius: 8, y: 4)
    }
}
