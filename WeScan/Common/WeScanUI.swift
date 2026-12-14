//
//  WeScanUI.swift
//  WeScan
//
//  Fork fnc-srl (2026). Configurazione UI esposta all'app host.
//

import UIKit

/**
 `WeScanUI` raccoglie i testi e i parametri visivi dell'interfaccia di scansione.
 Tutti i valori hanno default italiani e sono sovrascrivibili dall'app host
 (il plugin Cordova li imposta prima di presentare `ImageScannerController`).
 Riferimenti: fnc-srl/ForfettAppMobile#162.
 */
public enum WeScanUI {

    /// Titolo della schermata di scansione (barra di navigazione).
    public static var scanTitle: String = "Scansione documento"

    /// Pulsante di annullamento della scansione (in basso a sinistra).
    public static var cancelButtonTitle: String = "Annulla"

    /// Etichetta del toggle auto-scatto quando e' attivo.
    public static var autoLabel: String = "Auto"

    /// Etichetta del toggle auto-scatto quando e' disattivo.
    public static var manualLabel: String = "Manuale"

    /// Istruzione mostrata durante la scansione. `nil` = non mostrata.
    public static var instructionText: String? =
        "Appoggia il documento su una superficie scura e inquadra il documento nel riquadro"

    /// Titolo della schermata di modifica del ritaglio.
    public static var editTitle: String = "Modifica scansione"

    /// Pulsante di conferma della modifica del ritaglio.
    public static var nextLabel: String = "Avanti"

    /// Titolo della schermata di revisione post-scatto (`""` nasconde il titolo centrale).
    public static var reviewTitle: String = "Anteprima"

    /// Etichetta del pulsante di conferma in alto a destra nella schermata di revisione.
    public static var confirmButtonTitle: String = "Conferma"

    /// Pulsante della revisione che riapre l'editor degli angoli.
    public static var editCropLabel: String = "Modifica ritaglio"

    /// Toggle «Auto» / «Manuale» in alto a destra durante la scansione.
    /// `false` nasconde il pulsante mantenendo attivo l'auto-scatto e lo scatto manuale.
    public static var showsAutoScanControl: Bool = false

    /// Comando torcia nella schermata di scansione. `false` lo rimuove del tutto
    /// (nessun pulsante, torcia mai accesa dall'interfaccia). Default `true`:
    /// il comportamento delle app che usano gia' il fork resta invariato.
    public static var showsFlashControl: Bool = true

    /// Comando che ruota la FOTO nella schermata di ricontrollo. `false` lo rimuove
    /// del tutto: il pulsante non esiste piu' e nessuna rotazione viene richiesta,
    /// mentre l'orientamento della foto consegnata (crop, EXIF, input OCR) resta
    /// quello prodotto dall'acquisizione. Default `true`: le app che usano gia' il
    /// fork mantengono il comando e il comportamento invariati.
    public static var showsRotateControl: Bool = true

    /// Tessere: porta il lato lungo del ritaglio in orizzontale prima della revisione.
    /// Non modifica originale/angoli e non riconosce testo capovolto di 180 gradi.
    /// Default false: documenti generici e altri utilizzatori restano invariati.
    public static var normalizesCardOrientation: Bool = false

    public static var isPassportCapture = false
    public static var isPassportManual = false

    static let passportRatio: CGFloat = 125 / 88

    static func isPassportPage(_ quad: Quadrilateral, in size: CGSize, isSensorFrame: Bool) -> Bool {
        let points = [quad.topLeft, quad.topRight, quad.bottomLeft, quad.bottomRight]
        let xs = points.map { isSensorFrame ? $0.y : $0.x }
        let ys = points.map { isSensorFrame ? $0.x : $0.y }
        let width = isSensorFrame ? size.height : size.width
        let height = isSensorFrame ? size.width : size.height
        let tolerance: CGFloat = 0.16
        let minimumWidthFraction: CGFloat = 0.58
        let centerTolerance: CGFloat = 0.18
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(),
              left > 0, right < width, top > 0, bottom < height, bottom > top else {
            return false
        }

        let ratio = (right - left) / (bottom - top)

        return abs(ratio / passportRatio - 1) <= tolerance && right - left >= width * minimumWidthFraction &&
            abs((left + right - width) / 2) <= width * centerTolerance &&
            abs((top + bottom - height) / 2) <= width * centerTolerance
    }

    /// Colore del bordo del riquadro (scansione e modifica).
    public static var quadStrokeColor: UIColor =
        UIColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1.0) // systemBlue

    /// Spessore del bordo durante la scansione.
    public static var scanStrokeLineWidth: CGFloat = 3.0

    /// Spessore del bordo nella schermata di modifica.
    public static var editStrokeLineWidth: CGFloat = 2.0

    /// Opacita' della maschera scura fuori dal documento durante la scansione.
    public static var scanMaskAlpha: CGFloat = 0.35
}
