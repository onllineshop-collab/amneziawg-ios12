// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import UIKit
import MobileCoreServices
import UserNotifications
import Security

class TunnelsListTableViewController: UIViewController {

    var tunnelsManager: TunnelsManager?

    enum TableState: Equatable {
        case normal
        case rowSwiped
        case multiSelect(selectionCount: Int)
    }

    let tableView: UITableView = {
        let tableView = UITableView(frame: CGRect.zero, style: .plain)
        tableView.estimatedRowHeight = 60
        tableView.rowHeight = UITableView.automaticDimension
        tableView.separatorStyle = .none
        tableView.register(TunnelListCell.self)
        return tableView
    }()

    let centeredAddButton: BorderedTextButton = {
        let button = BorderedTextButton()
        button.title = tr("tunnelsListCenteredAddTunnelButtonTitle")
        button.isHidden = true
        return button
    }()

    let busyIndicator: UIActivityIndicatorView = {
        let busyIndicator: UIActivityIndicatorView
        busyIndicator = UIActivityIndicatorView(style: .gray)
        busyIndicator.hidesWhenStopped = true
        return busyIndicator
    }()

    private lazy var amneziaCountryButton: UIBarButtonItem = {
        return UIBarButtonItem(title: "🌍 Страна", style: .plain, target: self, action: #selector(amneziaCountryButtonTapped))
    }()

    var detailDisplayedTunnel: TunnelContainer?
    var tableState: TableState = .normal {
        didSet {
            handleTableStateChange()
        }
    }

    override func loadView() {
        view = UIView()
        view.backgroundColor = .wgSystemBackground

        tableView.dataSource = self
        tableView.delegate = self

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        view.addSubview(busyIndicator)
        busyIndicator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            busyIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            busyIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        view.addSubview(centeredAddButton)
        centeredAddButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            centeredAddButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            centeredAddButton.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        centeredAddButton.onTapped = { [weak self] in
            guard let self = self else { return }
            self.addButtonTapped(sender: self.centeredAddButton)
        }

        busyIndicator.startAnimating()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        tableState = .normal
        restorationIdentifier = "TunnelsListVC"
        updateAmneziaCountryButtonTitle()
    }

    func handleTableStateChange() {
        switch tableState {
        case .normal:
            let addButton = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addButtonTapped(sender:)))
            navigationItem.rightBarButtonItems = [addButton, amneziaCountryButton]
            navigationItem.leftBarButtonItem = UIBarButtonItem(title: tr("tunnelsListSettingsButtonTitle"), style: .plain, target: self, action: #selector(settingsButtonTapped(sender:)))
        case .rowSwiped:
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(doneButtonTapped))
            navigationItem.leftBarButtonItem = UIBarButtonItem(title: tr("tunnelsListSelectButtonTitle"), style: .plain, target: self, action: #selector(selectButtonTapped))
        case .multiSelect(let selectionCount):
            if selectionCount > 0 {
                navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelButtonTapped))
                navigationItem.leftBarButtonItem = UIBarButtonItem(title: tr("tunnelsListDeleteButtonTitle"), style: .plain, target: self, action: #selector(deleteButtonTapped(sender:)))
            } else {
                navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelButtonTapped))
                navigationItem.leftBarButtonItem = UIBarButtonItem(title: tr("tunnelsListSelectAllButtonTitle"), style: .plain, target: self, action: #selector(selectAllButtonTapped))
            }
        }
        if case .multiSelect(let selectionCount) = tableState, selectionCount > 0 {
            navigationItem.title = tr(format: "tunnelsListSelectedTitle (%d)", selectionCount)
        } else {
            navigationItem.title = tr("tunnelsListTitle")
        }
        if case .multiSelect = tableState {
            tableView.allowsMultipleSelectionDuringEditing = true
        } else {
            tableView.allowsMultipleSelectionDuringEditing = false
        }
    }

    func setTunnelsManager(tunnelsManager: TunnelsManager) {
        self.tunnelsManager = tunnelsManager
        tunnelsManager.tunnelsListDelegate = self

        busyIndicator.stopAnimating()
        tableView.reloadData()
        autoImportBundledPremiumKeyIfNeeded()
        centeredAddButton.isHidden = tunnelsManager.numberOfTunnels() > 0
    }

    override func viewWillAppear(_: Bool) {
        if let selectedRowIndexPath = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selectedRowIndexPath, animated: false)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        autoImportBundledPremiumKeyIfNeeded()
    }

    @objc func addButtonTapped(sender: AnyObject) {
        guard tunnelsManager != nil else { return }

        let alert = UIAlertController(title: "", message: tr("addTunnelMenuHeader"), preferredStyle: .actionSheet)
        let importFileAction = UIAlertAction(title: tr("addTunnelMenuImportFile"), style: .default) { [weak self] _ in
            self?.presentViewControllerForFileImport()
        }
        alert.addAction(importFileAction)

        let scanQRCodeAction = UIAlertAction(title: tr("addTunnelMenuQRCode"), style: .default) { [weak self] _ in
            self?.presentViewControllerForScanningQRCode()
        }
        alert.addAction(scanQRCodeAction)

        let createFromScratchAction = UIAlertAction(title: tr("addTunnelMenuFromScratch"), style: .default) { [weak self] _ in
            if let self = self, let tunnelsManager = self.tunnelsManager {
                self.presentViewControllerForTunnelCreation(tunnelsManager: tunnelsManager)
            }
        }
        alert.addAction(createFromScratchAction)

        let amneziaPremiumAction = UIAlertAction(title: "Amnezia Premium (vpn://)", style: .default) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.presentAmneziaPremiumKeyPrompt()
            }
        }
        alert.addAction(amneziaPremiumAction)

        let cancelAction = UIAlertAction(title: tr("actionCancel"), style: .cancel)
        alert.addAction(cancelAction)

        if let sender = sender as? UIBarButtonItem {
            alert.popoverPresentationController?.barButtonItem = sender
        } else if let sender = sender as? UIView {
            alert.popoverPresentationController?.sourceView = sender
            alert.popoverPresentationController?.sourceRect = sender.bounds
        }
        present(alert, animated: true, completion: nil)
    }

    @objc func settingsButtonTapped(sender: UIBarButtonItem) {
        guard tunnelsManager != nil else { return }

        let settingsVC = SettingsTableViewController(tunnelsManager: tunnelsManager)
        let settingsNC = UINavigationController(rootViewController: settingsVC)
        settingsNC.modalPresentationStyle = .formSheet
        present(settingsNC, animated: true)
    }

    func presentViewControllerForTunnelCreation(tunnelsManager: TunnelsManager) {
        let editVC = TunnelEditTableViewController(tunnelsManager: tunnelsManager)
        let editNC = UINavigationController(rootViewController: editVC)
        editNC.modalPresentationStyle = .fullScreen
        present(editNC, animated: true)
    }

    func presentViewControllerForFileImport() {
        let documentTypes = ["com.wireguard.config.quick", String(kUTTypeText), String(kUTTypeZipArchive)]
        let filePicker = UIDocumentPickerViewController(documentTypes: documentTypes, in: .import)
        filePicker.delegate = self
        present(filePicker, animated: true)
    }

    func presentViewControllerForScanningQRCode() {
        let scanQRCodeVC = QRScanViewController()
        scanQRCodeVC.delegate = self
        let scanQRCodeNC = UINavigationController(rootViewController: scanQRCodeVC)
        scanQRCodeNC.modalPresentationStyle = .fullScreen
        present(scanQRCodeNC, animated: true)
    }

    @objc func selectButtonTapped() {
        let shouldCancelSwipe = tableState == .rowSwiped
        tableState = .multiSelect(selectionCount: 0)
        if shouldCancelSwipe {
            tableView.setEditing(false, animated: false)
        }
        tableView.setEditing(true, animated: true)
    }

    @objc func doneButtonTapped() {
        tableState = .normal
        tableView.setEditing(false, animated: true)
    }

    @objc func selectAllButtonTapped() {
        guard tableView.isEditing else { return }
        guard let tunnelsManager = tunnelsManager else { return }
        for index in 0 ..< tunnelsManager.numberOfTunnels() {
            tableView.selectRow(at: IndexPath(row: index, section: 0), animated: false, scrollPosition: .none)
        }
        tableState = .multiSelect(selectionCount: tableView.indexPathsForSelectedRows?.count ?? 0)
    }

    @objc func cancelButtonTapped() {
        tableState = .normal
        tableView.setEditing(false, animated: true)
    }

    @objc func deleteButtonTapped(sender: AnyObject?) {
        guard let sender = sender as? UIBarButtonItem else { return }
        guard let tunnelsManager = tunnelsManager else { return }

        let selectedTunnelIndices = tableView.indexPathsForSelectedRows?.map { $0.row } ?? []
        let selectedTunnels = selectedTunnelIndices.compactMap { tunnelIndex in
            tunnelIndex >= 0 && tunnelIndex < tunnelsManager.numberOfTunnels() ? tunnelsManager.tunnel(at: tunnelIndex) : nil
        }
        guard !selectedTunnels.isEmpty else { return }
        let message = selectedTunnels.count == 1 ?
            tr(format: "deleteTunnelConfirmationAlertButtonMessage (%d)", selectedTunnels.count) :
            tr(format: "deleteTunnelsConfirmationAlertButtonMessage (%d)", selectedTunnels.count)
        let title = tr("deleteTunnelsConfirmationAlertButtonTitle")
        ConfirmationAlertPresenter.showConfirmationAlert(message: message, buttonTitle: title,
                                                         from: sender, presentingVC: self) { [weak self] in
            self?.tunnelsManager?.removeMultiple(tunnels: selectedTunnels) { [weak self] error in
                guard let self = self else { return }
                if let error = error {
                    ErrorPresenter.showErrorAlert(error: error, from: self)
                    return
                }
                self.tableState = .normal
                self.tableView.setEditing(false, animated: true)
            }
        }
    }

    func showTunnelDetail(for tunnel: TunnelContainer, animated: Bool) {
        guard let tunnelsManager = tunnelsManager else { return }
        guard let splitViewController = splitViewController else { return }
        guard let navController = navigationController else { return }

        let tunnelDetailVC = TunnelDetailTableViewController(tunnelsManager: tunnelsManager,
                                                             tunnel: tunnel)
        let tunnelDetailNC = UINavigationController(rootViewController: tunnelDetailVC)
        tunnelDetailNC.restorationIdentifier = "DetailNC"
        if splitViewController.isCollapsed && navController.viewControllers.count > 1 {
            navController.setViewControllers([self, tunnelDetailNC], animated: animated)
        } else {
            splitViewController.showDetailViewController(tunnelDetailNC, sender: self, animated: animated)
        }
        detailDisplayedTunnel = tunnel
        self.presentedViewController?.dismiss(animated: false, completion: nil)
    }
}

extension TunnelsListTableViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let tunnelsManager = tunnelsManager else { return }
        TunnelImporter.importFromFile(urls: urls, into: tunnelsManager, sourceVC: self, errorPresenterType: ErrorPresenter.self)
    }
}

extension TunnelsListTableViewController: QRScanViewControllerDelegate {
    func addScannedQRCode(tunnelConfiguration: TunnelConfiguration, qrScanViewController: QRScanViewController,
                          completionHandler: (() -> Void)?) {
        tunnelsManager?.add(tunnelConfiguration: tunnelConfiguration) { result in
            switch result {
            case .failure(let error):
                ErrorPresenter.showErrorAlert(error: error, from: qrScanViewController, onDismissal: completionHandler)
            case .success:
                completionHandler?()
            }
        }
    }
}

extension TunnelsListTableViewController: UITableViewDataSource {
    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return (tunnelsManager?.numberOfTunnels() ?? 0)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell: TunnelListCell = tableView.dequeueReusableCell(for: indexPath)
        if let tunnelsManager = tunnelsManager {
            let tunnel = tunnelsManager.tunnel(at: indexPath.row)
            cell.tunnel = tunnel
            cell.onSwitchToggled = { [weak self] isOn in
                guard let self = self, let tunnelsManager = self.tunnelsManager else { return }
                if tunnel.hasOnDemandRules {
                    tunnelsManager.setOnDemandEnabled(isOn, on: tunnel) { error in
                        if error == nil && !isOn {
                            tunnelsManager.startDeactivation(of: tunnel)
                        }
                    }
                } else {
                    if isOn {
                        tunnelsManager.startActivation(of: tunnel)
                    } else {
                        tunnelsManager.startDeactivation(of: tunnel)
                    }
                }
            }
        }
        return cell
    }
}

extension TunnelsListTableViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard !tableView.isEditing else {
            tableState = .multiSelect(selectionCount: tableView.indexPathsForSelectedRows?.count ?? 0)
            return
        }
        guard let tunnelsManager = tunnelsManager else { return }
        let tunnel = tunnelsManager.tunnel(at: indexPath.row)
        showTunnelDetail(for: tunnel, animated: true)
    }

    func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        guard !tableView.isEditing else {
            tableState = .multiSelect(selectionCount: tableView.indexPathsForSelectedRows?.count ?? 0)
            return
        }
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let deleteAction = UIContextualAction(style: .destructive, title: tr("tunnelsListSwipeDeleteButtonTitle")) { [weak self] _, _, completionHandler in
            guard let tunnelsManager = self?.tunnelsManager else { return }
            let tunnel = tunnelsManager.tunnel(at: indexPath.row)
            tunnelsManager.remove(tunnel: tunnel) { error in
                if error != nil {
                    ErrorPresenter.showErrorAlert(error: error!, from: self)
                    completionHandler(false)
                } else {
                    completionHandler(true)
                }
            }
        }
        return UISwipeActionsConfiguration(actions: [deleteAction])
    }

    func tableView(_ tableView: UITableView, willBeginEditingRowAt indexPath: IndexPath) {
        if tableState == .normal {
            tableState = .rowSwiped
        }
    }

    func tableView(_ tableView: UITableView, didEndEditingRowAt indexPath: IndexPath?) {
        if tableState == .rowSwiped {
            tableState = .normal
        }
    }
}

extension TunnelsListTableViewController: TunnelsManagerListDelegate {
    func tunnelAdded(at index: Int) {
        tableView.insertRows(at: [IndexPath(row: index, section: 0)], with: .automatic)
        centeredAddButton.isHidden = (tunnelsManager?.numberOfTunnels() ?? 0 > 0)
    }

    func tunnelModified(at index: Int) {
        tableView.reloadRows(at: [IndexPath(row: index, section: 0)], with: .automatic)
    }

    func tunnelMoved(from oldIndex: Int, to newIndex: Int) {
        tableView.moveRow(at: IndexPath(row: oldIndex, section: 0), to: IndexPath(row: newIndex, section: 0))
    }

    func tunnelRemoved(at index: Int, tunnel: TunnelContainer) {
        tableView.deleteRows(at: [IndexPath(row: index, section: 0)], with: .automatic)
        centeredAddButton.isHidden = tunnelsManager?.numberOfTunnels() ?? 0 > 0
        if detailDisplayedTunnel == tunnel, let splitViewController = splitViewController {
            if splitViewController.isCollapsed != false {
                (splitViewController.viewControllers[0] as? UINavigationController)?.popToRootViewController(animated: false)
            } else {
                let detailVC = UIViewController()
                detailVC.view.backgroundColor = .wgSystemBackground
                let detailNC = UINavigationController(rootViewController: detailVC)
                splitViewController.showDetailViewController(detailNC, sender: self)
            }
            detailDisplayedTunnel = nil
            if let presentedNavController = self.presentedViewController as? UINavigationController, presentedNavController.viewControllers.first is TunnelEditTableViewController {
                self.presentedViewController?.dismiss(animated: false, completion: nil)
            }
        }
    }

    // MARK: - Amnezia Premium country switcher

    func updateAmneziaCountryButtonTitle() {
        if let country = AmneziaPremiumStore.selectedCountry() {
            amneziaCountryButton.title = "🌍 \(country.name)"
        } else {
            amneziaCountryButton.title = "🌍 Страна"
        }
    }

    @objc func amneziaCountryButtonTapped() {
        guard let tunnelsManager = tunnelsManager else { return }
        guard let key = AmneziaPremiumStore.premiumKey else {
            presentAmneziaPremiumKeyPrompt()
            return
        }
        let countries = AmneziaPremiumStore.countries()
        if countries.isEmpty {
            let progress = UIAlertController(title: "Amnezia Premium", message: "Загрузка списка стран…", preferredStyle: .alert)
            present(progress, animated: true)
            let selectedCode = AmneziaPremiumStore.selectedCountry()?.code
            AmneziaPremiumImporter.fetchTunnelConfiguration(from: key, serverCountryCode: selectedCode) { [weak self] result in
                progress.dismiss(animated: true) {
                    guard let self = self else { return }
                    switch result {
                    case .success(let fetched):
                        AmneziaPremiumStore.save(from: fetched)
                        self.updateAmneziaCountryButtonTitle()
                        self.presentAmneziaCountryPicker(countries: fetched.countries, key: key, tunnelsManager: tunnelsManager)
                    case .failure(let error):
                        amneziaImportDebugLog("countries fetch FAILED: \(error.localizedDescription)")
                        self.showAmneziaPremiumError(error.localizedDescription)
                    }
                }
            }
            return
        }
        presentAmneziaCountryPicker(countries: countries, key: key, tunnelsManager: tunnelsManager)
    }

    private func presentAmneziaCountryPicker(countries: [AmneziaPremiumCountry], key: String, tunnelsManager: TunnelsManager) {
        guard !countries.isEmpty else {
            showAmneziaPremiumError("Список стран пуст. Обновите подписку Amnezia Premium.")
            return
        }
        let selectedCode = AmneziaPremiumStore.selectedCountry()?.code
        let picker = AmneziaCountryPickerController(countries: countries, selectedCode: selectedCode) { [weak self] country in
            guard let self = self else { return }
            self.dismiss(animated: true) {
                self.applyAmneziaCountry(country, key: key, tunnelsManager: tunnelsManager)
            }
        }
        let nav = UINavigationController(rootViewController: picker)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func applyAmneziaCountry(_ country: AmneziaPremiumCountry, key: String, tunnelsManager: TunnelsManager) {
        amneziaImportDebugLog("country switch requested: \(country.code) \(country.name)")
        let progress = UIAlertController(title: "Amnezia Premium", message: "Получение конфигурации: \(country.name)…", preferredStyle: .alert)
        present(progress, animated: true)
        AmneziaPremiumImporter.fetchTunnelConfiguration(from: key, serverCountryCode: country.code) { [weak self] result in
            progress.dismiss(animated: true) {
                guard let self = self else { return }
                switch result {
                case .success(let fetched):
                    let tunnelConfiguration = fetched.tunnelConfiguration
                    amneziaImportDebugLog("country switch fetch OK: name=\(tunnelConfiguration.name ?? "nil") peers=\(tunnelConfiguration.peers.count) countries=\(fetched.countries.count) selected=\(fetched.selectedCountryName ?? "?")")
                    AmneziaPremiumStore.save(from: fetched)
                    self.updateAmneziaCountryButtonTitle()
                    self.applyAmneziaTunnelConfiguration(tunnelConfiguration, tunnelsManager: tunnelsManager)
                case .failure(let error):
                    amneziaImportDebugLog("country switch fetch FAILED: \(error.localizedDescription)")
                    self.showAmneziaPremiumError(error.localizedDescription)
                }
            }
        }
    }

    private func applyAmneziaTunnelConfiguration(_ tunnelConfiguration: TunnelConfiguration, tunnelsManager: TunnelsManager) {
        let targetName = tunnelConfiguration.name ?? "Amnezia Premium"
        guard let tunnel = tunnelsManager.firstTunnel(named: targetName) else {
            tunnelsManager.add(tunnelConfiguration: tunnelConfiguration, onDemandOption: .off) { [weak self] addResult in
                switch addResult {
                case .success(let tunnel):
                    amneziaImportDebugLog("country switch add OK, starting activation")
                    tunnelsManager.startActivation(of: tunnel)
                case .failure(let error):
                    let text = error.alertText
                    amneziaImportDebugLog("country switch add FAILED: \(text.title) | \(text.message)")
                    self?.showAmneziaPremiumError("Ошибка создания туннеля: \(text.title): \(text.message)")
                }
            }
            return
        }
        tunnelsManager.modify(tunnel: tunnel, tunnelConfiguration: tunnelConfiguration, onDemandOption: .off) { [weak self] error in
            if let error = error {
                let text = error.alertText
                amneziaImportDebugLog("country switch modify FAILED: \(text.title) | \(text.message)")
                self?.showAmneziaPremiumError("Ошибка обновления туннеля: \(text.title): \(text.message)")
            } else {
                amneziaImportDebugLog("country switch modify OK, tunnel status=\(tunnel.status.rawValue)")
                if tunnel.status == .inactive {
                    tunnelsManager.startActivation(of: tunnel)
                }
            }
        }
    }
}

extension UISplitViewController {
    func showDetailViewController(_ viewController: UIViewController, sender: Any?, animated: Bool) {
        if animated {
            showDetailViewController(viewController, sender: sender)
        } else {
            UIView.performWithoutAnimation {
                showDetailViewController(viewController, sender: sender)
            }
        }
    }
}


// MARK: - Amnezia Premium subscription import (vpn:// key)

private var amneziaDidAutoImportBundledKey = false

private let amneziaProdGatewayPublicKeyDERBase64 = "MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAj5mxl/4DL3Sk89ntxs5GX3JawGQWIoq6rvNkOzNGuNgedNS2+pi6hZl3Izl1Io9om4KiUlMT6mgLO1hTr9q+s7CYhlvroFA7ErucF+9L+7FCt0Igi0kIK/R2/vxd/2HaUrorn/aSvvutkYwbfxqWSwtzE+RuBeDWGvEt937OW0oqYONPYv9E4T56Dz/EZ6v2t8ejAnKLbGD/GocMmipK7etFSiSMAB2RmaztqTq4NleBepfO80XpYlW9pCSXuHcE8wxHczkzxsbyMAMsG/K3vUQY6qPtohqqzSSBwa/8u2ptNHBeor7l7DdYXeR/Nqcc4z92VUkZ5lOVR4evkS5V/wQqp5tnOJEj3NjUhEhXFoNEapbZd1bh6iQoUk7jC1TdvKJ/nPKGZAsHRpr0rNKzfx/N/Oo6lr2yh/+ps6VxTkbPmB6E85WOO3UvjImZUY0XQdBjWle/4iJLdEC77Nr0jXhdgeypucy6jkB6iBHMeVMlrNMEV7UxoBR/cCNx55zu/8sml5ByiDvCDT7sRomNNgVt5S/FaVjYuzFUifJ12ToChXFgESKFmuso7WluEaWvMIGREdrMrKQKHfYLOzWF2B5ZJDqw4o03fU4J/6rw61M1b+rjVpXMjPnzc2A+RgcjTvXv955gfZkwe4lt5wk/3j8zMVo3+zLrMTAaEeIUM0UCAwEAAQ=="

@_silgen_name("uncompress")
private func amneziaZlibUncompress(_ dest: UnsafeMutablePointer<UInt8>?, _ destLen: UnsafeMutablePointer<UInt>?, _ source: UnsafePointer<UInt8>?, _ sourceLen: UInt) -> Int32

private func amneziaRandomBytes(_ count: Int) -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
    if status != errSecSuccess { return Data() }
    return Data(bytes)
}

private func amneziaBase64URLDecode(_ input: String) -> Data? {
    var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
    s = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while s.count % 4 != 0 { s.append("=") }
    return Data(base64Encoded: s, options: [])
}

private func amneziaInflate(_ data: Data) -> Data? {
    for capacity in [64 * 1024, 512 * 1024, 4 * 1024 * 1024] {
        var out = [UInt8](repeating: 0, count: capacity)
        var outLen = UInt(capacity)
        let rc: Int32 = data.withUnsafeBytes { inPtr in
            out.withUnsafeMutableBufferPointer { outPtr in
                return amneziaZlibUncompress(outPtr.baseAddress, &outLen, inPtr.bindMemory(to: UInt8.self).baseAddress, UInt(data.count))
            }
        }
        if rc == 0 {
            return Data(out.prefix(Int(outLen)))
        }
    }
    return nil
}

private func amneziaDecodeVpnKey(_ key: String) -> Data? {
    var s = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("vpn://") { s.removeFirst(6) }
    guard let raw = amneziaBase64URLDecode(s) else { return nil }
    if raw.count > 4 {
        if let inflated = amneziaInflate(raw.subdata(in: 4..<raw.count)) { return inflated }
    }
    if let inflated = amneziaInflate(raw) { return inflated }
    return raw
}

private func amneziaAESCrypt(_ operation: CCOperation, data: Data, key: Data, iv: Data) -> Data? {
    let outCapacity = data.count + Int(kCCBlockSizeAES128)
    var out = Data(count: outCapacity)
    var outMoved = 0
    let status: CCCryptorStatus = out.withUnsafeMutableBytes { outPtr in
        data.withUnsafeBytes { inPtr in
            key.withUnsafeBytes { keyPtr in
                iv.withUnsafeBytes { ivPtr in
                    return CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                   keyPtr.baseAddress, key.count, ivPtr.baseAddress,
                                   inPtr.baseAddress, data.count, outPtr.baseAddress, outCapacity, &outMoved)
                }
            }
        }
    }
    if status != kCCSuccess { return nil }
    return Data(out.prefix(outMoved))
}

private func amneziaJSONObject(_ data: Data) -> [String: Any]? {
    return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
}

private func amneziaJSONData(_ object: [String: Any]) -> Data? {
    return try? JSONSerialization.data(withJSONObject: object, options: [])
}

private struct AmneziaGatewayError: LocalizedError {
    let message: String
    var errorDescription: String? { return message }
}

private struct AmneziaPremiumCountry: Codable, Equatable {
    let code: String
    let name: String
}

private struct AmneziaPremiumFetchResult {
    let tunnelConfiguration: TunnelConfiguration
    let countries: [AmneziaPremiumCountry]
    let selectedCountryCode: String?
    let selectedCountryName: String?
}

private enum AmneziaPremiumStore {
    private static let keyDefaultsKey = "amneziaPremiumStoredKey"
    private static let countriesDefaultsKey = "amneziaPremiumCountries"
    private static let countryCodeDefaultsKey = "amneziaPremiumSelectedCountryCode"
    private static let countryNameDefaultsKey = "amneziaPremiumSelectedCountryName"

    private static let infoKeyName = "AmneziaPremiumKey"
    private static let infoCountriesName = "AmneziaPremiumCountries"
    private static let infoCountryCodeName = "AmneziaPremiumCountryCode"
    private static let infoCountryNameName = "AmneziaPremiumCountryName"

    static var premiumKey: String? {
        if let bundled = Bundle.main.object(forInfoDictionaryKey: infoKeyName) as? String,
           bundled.hasPrefix("vpn://") {
            return bundled
        }
        if let stored = UserDefaults.standard.string(forKey: keyDefaultsKey),
           stored.hasPrefix("vpn://") {
            return stored
        }
        return nil
    }

    static func saveKey(_ key: String) {
        UserDefaults.standard.set(key, forKey: keyDefaultsKey)
    }

    static func countries() -> [AmneziaPremiumCountry] {
        if let data = UserDefaults.standard.data(forKey: countriesDefaultsKey),
           let list = try? JSONDecoder().decode([AmneziaPremiumCountry].self, from: data),
           !list.isEmpty {
            return list
        }
        if let json = Bundle.main.object(forInfoDictionaryKey: infoCountriesName) as? String,
           let data = json.data(using: .utf8),
           let list = try? JSONDecoder().decode([AmneziaPremiumCountry].self, from: data),
           !list.isEmpty {
            return list
        }
        return []
    }

    static func selectedCountry() -> AmneziaPremiumCountry? {
        let defaults = UserDefaults.standard
        if let code = defaults.string(forKey: countryCodeDefaultsKey), !code.isEmpty {
            let name = defaults.string(forKey: countryNameDefaultsKey) ?? code
            return AmneziaPremiumCountry(code: code, name: name)
        }
        if let code = Bundle.main.object(forInfoDictionaryKey: infoCountryCodeName) as? String, !code.isEmpty {
            let name = (Bundle.main.object(forInfoDictionaryKey: infoCountryNameName) as? String) ?? code
            return AmneziaPremiumCountry(code: code, name: name)
        }
        return nil
    }

    static func saveSelection(country: AmneziaPremiumCountry?, countries: [AmneziaPremiumCountry]) {
        let defaults = UserDefaults.standard
        if !countries.isEmpty, let data = try? JSONEncoder().encode(countries) {
            defaults.set(data, forKey: countriesDefaultsKey)
        }
        if let country = country {
            defaults.set(country.code, forKey: countryCodeDefaultsKey)
            defaults.set(country.name, forKey: countryNameDefaultsKey)
        }
    }

    static func save(from result: AmneziaPremiumFetchResult) {
        var selected: AmneziaPremiumCountry?
        if let name = result.selectedCountryName, !name.isEmpty {
            let code = result.selectedCountryCode ?? ""
            if !code.isEmpty {
                selected = AmneziaPremiumCountry(code: code, name: name)
            }
        } else if let code = result.selectedCountryCode, !code.isEmpty {
            let name = result.countries.first(where: { $0.code == code })?.name ?? code
            selected = AmneziaPremiumCountry(code: code, name: name)
        }
        saveSelection(country: selected, countries: result.countries)
    }
}

private final class AmneziaPremiumImporter {
    static func fetchTunnelConfiguration(
        from key: String, serverCountryCode: String? = nil,
        completion: @escaping (Result<AmneziaPremiumFetchResult, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try fetchSynchronously(key: key, serverCountryCode: serverCountryCode)
                DispatchQueue.main.async { completion(.success(result)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    private static func fetchSynchronously(key: String, serverCountryCode: String?) throws -> AmneziaPremiumFetchResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("vpn://"), let subData = amneziaDecodeVpnKey(trimmed),
              let subscription = amneziaJSONObject(subData),
              let apiConfig = subscription["api_config"] as? [String: Any],
              let serviceType = apiConfig["service_type"] as? String,
              let serviceProtocol = apiConfig["service_protocol"] as? String,
              let country = apiConfig["user_country_code"] as? String,
              let authData = subscription["auth_data"] as? [String: Any] else {
            throw AmneziaGatewayError(message: "Неверный формат ключа Amnezia Premium")
        }
        if !serviceType.contains("premium") {
            throw AmneziaGatewayError(message: "Ключ не является подпиской Amnezia Premium")
        }
        if serviceProtocol != "awg" {
            throw AmneziaGatewayError(message: "В ключе указан протокол \(serviceProtocol); этот клиент пока поддерживает AmneziaWG (awg). Переключи протокол в Amnezia на AmneziaWG.")
        }
        let privateKey = PrivateKey()
        let publicKey = privateKey.publicKey.base64Key
        var payload: [String: Any] = [
            "os_version": "ios",
            "app_version": "5.1.1.10",
            "cli_name": "AmneziaVPN",
            "app_language": "ru",
            "installation_uuid": UUID().uuidString.lowercased(),
            "user_country_code": country,
            "service_type": serviceType,
            "service_protocol": serviceProtocol,
            "public_key": publicKey,
            "auth_data": authData
        ]
        if let serverCountryCode = serverCountryCode, !serverCountryCode.isEmpty {
            payload["server_country_code"] = serverCountryCode
        }
        guard let payloadData = amneziaJSONData(payload) else {
            throw AmneziaGatewayError(message: "Не удалось подготовить запрос")
        }
        let aesKey = amneziaRandomBytes(32)
        let aesIV = amneziaRandomBytes(32)
        let aesSalt = amneziaRandomBytes(8)
        guard aesKey.count == 32, aesIV.count == 32, aesSalt.count == 8 else {
            throw AmneziaGatewayError(message: "Ошибка генерации случайных данных")
        }
        let keysObject: [String: Any] = [
            "aes_key": aesKey.base64EncodedString(),
            "aes_iv": aesIV.base64EncodedString(),
            "aes_salt": aesSalt.base64EncodedString()
        ]
        guard let keysJSON = amneziaJSONData(keysObject),
              let der = Data(base64Encoded: amneziaProdGatewayPublicKeyDERBase64) else {
            throw AmneziaGatewayError(message: "Ошибка ключа шлюза")
        }
        var secError: Unmanaged<CFError>?
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic
        ]
        guard let pubKey = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &secError) else {
            throw AmneziaGatewayError(message: "Не удалось загрузить ключ шлюза")
        }
        guard let encryptedKeysCF = SecKeyCreateEncryptedData(pubKey, .rsaEncryptionPKCS1, keysJSON as CFData, &secError) else {
            throw AmneziaGatewayError(message: "Ошибка шифрования запроса")
        }
        let encryptedKeys = encryptedKeysCF as Data
        guard let encryptedPayload = amneziaAESCrypt(CCOperation(kCCEncrypt), data: payloadData, key: aesKey, iv: aesIV) else {
            throw AmneziaGatewayError(message: "Ошибка шифрования данных")
        }
        let bodyObject: [String: Any] = [
            "key_payload": encryptedKeys.base64EncodedString(),
            "api_payload": encryptedPayload.base64EncodedString()
        ]
        guard let body = amneziaJSONData(bodyObject) else {
            throw AmneziaGatewayError(message: "Ошибка сборки запроса")
        }
        let url = URL(string: "http://gw.amnezia.org:80/v1/config")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Client-Request-ID")
        request.setValue("AmneziaVPN/5.1.1.10", forHTTPHeaderField: "User-Agent")
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var responseData: Data?
        var responseError: Error?
        var statusCode = 0
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: request) { data, response, error in
            responseData = data
            responseError = error
            if let http = response as? HTTPURLResponse { statusCode = http.statusCode }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 25) == .timedOut {
            task.cancel()
            session.invalidateAndCancel()
            throw AmneziaGatewayError(message: "Шлюз Amnezia не отвечает (таймаут)")
        }
        session.finishTasksAndInvalidate()
        if let error = responseError {
            throw AmneziaGatewayError(message: "Ошибка сети: \(error.localizedDescription)")
        }
        guard let rawResponse = responseData, !rawResponse.isEmpty else {
            throw AmneziaGatewayError(message: "Пустой ответ шлюза (HTTP \(statusCode))")
        }
        guard let decrypted = amneziaAESCrypt(CCOperation(kCCDecrypt), data: rawResponse, key: aesKey, iv: aesIV),
              let gatewayJSON = amneziaJSONObject(decrypted) else {
            throw AmneziaGatewayError(message: "Не удалось расшифровать ответ шлюза (HTTP \(statusCode))")
        }
        let httpStatus = (gatewayJSON["http_status"] as? NSNumber)?.intValue ?? statusCode
        if httpStatus >= 400 {
            let msg = (gatewayJSON["message"] as? String) ?? "Ошибка шлюза (\(httpStatus))"
            throw AmneziaGatewayError(message: msg)
        }
        guard let configKey = gatewayJSON["config"] as? String, !configKey.isEmpty else {
            let msg = (gatewayJSON["message"] as? String) ?? "Шлюз не вернул конфигурацию подписки"
            throw AmneziaGatewayError(message: msg)
        }
        guard let serverData = amneziaDecodeVpnKey(configKey),
              let serverJSON = amneziaJSONObject(serverData),
              let containers = serverJSON["containers"] as? [[String: Any]] else {
            throw AmneziaGatewayError(message: "Не удалось разобрать конфигурацию сервера")
        }
        let responseApiConfig = serverJSON["api_config"] as? [String: Any]
        var countries = [AmneziaPremiumCountry]()
        if let rawCountries = responseApiConfig?["available_countries"] as? [[String: Any]] {
            for raw in rawCountries {
                guard let code = raw["server_country_code"] as? String,
                      let name = raw["server_country_name"] as? String else { continue }
                if let protocols = raw["available_protocols"] as? [String], !protocols.contains("awg") {
                    continue
                }
                countries.append(AmneziaPremiumCountry(code: code, name: name))
            }
        }
        let selectedCountryCode = responseApiConfig?["server_country_code"] as? String
        let selectedCountryName = responseApiConfig?["server_country_name"] as? String
        var wgQuickConfig: String?
        let serverName = (serverJSON["name"] as? String) ?? "Amnezia Premium"
        for container in containers {
            guard let awg = container["awg"] as? [String: Any] else { continue }
            if let lastConfigString = awg["last_config"] as? String,
               let lastData = lastConfigString.data(using: .utf8),
               let lastJSON = amneziaJSONObject(lastData),
               let config = lastJSON["config"] as? String {
                wgQuickConfig = config
                break
            }
            if let lastJSON = awg["last_config"] as? [String: Any],
               let config = lastJSON["config"] as? String {
                wgQuickConfig = config
                break
            }
        }
        guard var config = wgQuickConfig else {
            throw AmneziaGatewayError(message: "В ответе подписки нет AmneziaWG-конфигурации")
        }
        config = config.replacingOccurrences(of: "$WIREGUARD_CLIENT_PRIVATE_KEY", with: privateKey.base64Key)
        if config.contains("$WIREGUARD_CLIENT_PRIVATE_KEY") {
            throw AmneziaGatewayError(message: "Не удалось подставить ключ клиента")
        }
        do {
            let tunnelConfiguration = try TunnelConfiguration(fromWgQuickConfig: config, called: serverName)
            return AmneziaPremiumFetchResult(
                tunnelConfiguration: tunnelConfiguration,
                countries: countries,
                selectedCountryCode: selectedCountryCode,
                selectedCountryName: selectedCountryName)
        } catch {
            throw AmneziaGatewayError(message: "Ошибка разбора конфигурации AmneziaWG: \(error)")
        }
    }
}

private final class AmneziaCountryPickerController: UITableViewController {
    private let countries: [AmneziaPremiumCountry]
    private let selectedCode: String?
    private let onSelect: (AmneziaPremiumCountry) -> Void

    init(countries: [AmneziaPremiumCountry], selectedCode: String?, onSelect: @escaping (AmneziaPremiumCountry) -> Void) {
        self.countries = countries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        self.selectedCode = selectedCode
        self.onSelect = onSelect
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Страна сервера"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "country")
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Отмена", style: .plain, target: self, action: #selector(cancelTapped))
    }

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return countries.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "country", for: indexPath)
        let country = countries[indexPath.row]
        cell.textLabel?.text = country.name
        cell.accessoryType = (country.code == selectedCode) ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onSelect(countries[indexPath.row])
    }
}


extension TunnelsListTableViewController {
    func presentAmneziaPremiumKeyPrompt() {
        guard let tunnelsManager = tunnelsManager else { return }
        let alert = UIAlertController(title: "Amnezia Premium", message: "Вставь ключ подписки vpn://", preferredStyle: .alert)
        alert.addTextField { textField in
            textField.placeholder = "vpn://..."
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
            textField.spellCheckingType = .no
            textField.font = UIFont.systemFont(ofSize: 13)
            if let paste = UIPasteboard.general.string, paste.hasPrefix("vpn://") {
                textField.text = paste
            }
        }
        let addAction = UIAlertAction(title: "Добавить", style: .default) { [weak self, weak alert] _ in
            guard let self = self,
                  let key = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !key.isEmpty else { return }
            let progress = UIAlertController(title: "Amnezia Premium", message: "Получаю конфигурацию…", preferredStyle: .alert)
            self.present(progress, animated: true)
            AmneziaPremiumImporter.fetchTunnelConfiguration(from: key) { result in
                progress.dismiss(animated: true) {
                    switch result {
                    case .success(let fetched):
                        AmneziaPremiumStore.saveKey(key)
                        AmneziaPremiumStore.save(from: fetched)
                        self.updateAmneziaCountryButtonTitle()
                        let tunnelConfiguration = fetched.tunnelConfiguration
                        tunnelsManager.add(tunnelConfiguration: tunnelConfiguration, onDemandOption: .off) { addResult in
                            switch addResult {
                            case .success(let tunnel):
                                tunnelsManager.startActivation(of: tunnel)
                            case .failure(let error):
                                let text = error.alertText
                                self.showAmneziaPremiumError(text.title + ": " + text.message)
                            }
                        }
                    case .failure(let error):
                        self.showAmneziaPremiumError(error.localizedDescription)
                    }
                }
            }
        }
        alert.addAction(addAction)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        present(alert, animated: true)
    }

    func showAmneziaPremiumError(_ message: String) {
        let alert = UIAlertController(title: "Amnezia Premium", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}


private func amneziaImportDebugLog(_ message: String) {
    let line = "[\(Date())] \(message)\n"
    let fm = FileManager.default
    if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.org.amnezia.awg") {
        let url = group.appendingPathComponent("import-debug.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8) ?? Data())
            handle.closeFile()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

extension TunnelsListTableViewController {
    func autoImportBundledPremiumKeyIfNeeded() {
        let defaults = UserDefaults.standard
        let key = Bundle.main.object(forInfoDictionaryKey: "AmneziaPremiumKey") as? String
        let bundledConfig = Bundle.main.object(forInfoDictionaryKey: "AmneziaPremiumConfig") as? String
        amneziaImportDebugLog("autoImport called manager=\(tunnelsManager != nil) key=\(key?.count ?? -1) bundledConfig=\(bundledConfig?.count ?? -1) tunnels=\(tunnelsManager?.numberOfTunnels() ?? -1) doneFlag=\(defaults.bool(forKey: "amneziaAutoImportDone"))")
        guard !amneziaDidAutoImportBundledKey, !defaults.bool(forKey: "amneziaAutoImportDone"),
              let tunnelsManager = tunnelsManager else { return }
        guard (key?.hasPrefix("vpn://") ?? false) || (bundledConfig?.isEmpty == false) else { return }
        amneziaDidAutoImportBundledKey = true
        defaults.set(true, forKey: "amneziaAutoImportDone")
        if tunnelsManager.numberOfTunnels() > 0 {
            amneziaImportDebugLog("skip: tunnels already exist")
            return
        }
        let finishAdd: (TunnelConfiguration) -> Void = { tunnelConfiguration in
            DispatchQueue.main.async {
                amneziaImportDebugLog("adding tunnel name=\(tunnelConfiguration.name ?? "nil") peers=\(tunnelConfiguration.peers.count)")
                tunnelsManager.add(tunnelConfiguration: tunnelConfiguration, onDemandOption: .off) { addResult in
                    switch addResult {
                    case .success(let tunnel):
                        amneziaImportDebugLog("tunnel add OK, starting activation")
                        tunnelsManager.startActivation(of: tunnel)
                    case .failure(let error):
                        let text = error.alertText
                        amneziaImportDebugLog("tunnel add FAILED: \(text.title) | \(text.message)")
                        self.showAmneziaPremiumError("Ошибка создания туннеля: \(text.title): \(text.message)")
                    }
                }
            }
        }
        if let bundledConfig = bundledConfig, !bundledConfig.isEmpty {
            do {
                let config = try TunnelConfiguration(fromWgQuickConfig: bundledConfig, called: "Amnezia Premium")
                amneziaImportDebugLog("parsed bundled config OK")
                finishAdd(config)
            } catch {
                amneziaImportDebugLog("bundled config parse FAILED: \(error)")
                self.showAmneziaPremiumError("Ошибка разбора конфигурации: \(error)")
            }
            return
        }
        guard let key = key else { return }
        AmneziaPremiumImporter.fetchTunnelConfiguration(from: key) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let fetched):
                    AmneziaPremiumStore.save(from: fetched)
                    self.updateAmneziaCountryButtonTitle()
                    amneziaImportDebugLog("fetch config OK countries=\(fetched.countries.count) selected=\(fetched.selectedCountryName ?? "?")")
                    finishAdd(fetched.tunnelConfiguration)
                case .failure(let error):
                    amneziaImportDebugLog("fetch config FAILED: \(error.localizedDescription)")
                    self.showAmneziaPremiumError("Ошибка получения подписки: \(error.localizedDescription)")
                }
            }
        }
    }
}
