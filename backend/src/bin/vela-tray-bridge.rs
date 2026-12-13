//! Separate lifetime: XEmbed owns windows and must release them on shell exit.
fn main() {
    if let Err(error) = xembsni::run() {
        eprintln!("Vela tray bridge: {error}");
        std::process::exit(1);
    }
}
